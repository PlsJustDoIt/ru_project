import { readFileSync } from 'fs';
import { cert, initializeApp } from 'firebase-admin/app';
import { getMessaging, FidMulticastMessage } from 'firebase-admin/messaging';
import Device from '../models/device.js';
import logger from './logger.js';

export type PushMessage = {
    fids: string[];
    title: string;
    body: string;
    /** Une notification remplace la précédente de même tag. */
    tag: string;
    /** Au-delà, un appareil resté injoignable ne la recevra plus. */
    ttlSeconds: number;
    data: Record<string, string>;
};

/** Envoie et renvoie les fids que Firebase déclare désinscrits. */
export type PushSender = (message: PushMessage) => Promise<string[]>;

/** Limite de destinataires par envoi imposée par Firebase. */
const BATCH_SIZE = 500;
const DAY_SECONDS = 24 * 60 * 60;
/** Canal Android créé par l'appli (MainActivity.kt). */
const ANDROID_CHANNEL_ID = 'messages';
const UNREGISTERED_CODE = 'messaging/installation-id-not-registered';

/** null : push désactivés (dev, tests, clé absente). */
let sender: PushSender | null = null;

export const setPushSender = (newSender: PushSender | null): void => {
    sender = newSender;
};

/** Message au format Firebase. */
export const toFirebaseMessage = ({ fids, title, body, tag, ttlSeconds, data }: PushMessage): FidMulticastMessage => ({
    fids,
    notification: { title, body },
    data,
    android: {
        priority: 'high',
        ttl: ttlSeconds * 1000,
        notification: { channelId: ANDROID_CHANNEL_ID, tag },
    },
    webpush: {
        headers: { TTL: String(ttlSeconds) },
        // renotify : sans lui, remplacer une notification de même tag est muet.
        notification: { icon: '/icons/Icon-192.png', tag, renotify: true },
    },
});

const createFirebaseSender = (serviceAccountPath: string): PushSender => {
    const serviceAccount = JSON.parse(readFileSync(serviceAccountPath, 'utf8'));
    const messaging = getMessaging(initializeApp({ credential: cert(serviceAccount) }));

    return async (message) => {
        const { responses } = await messaging.sendEachForMulticast(toFirebaseMessage(message));
        const unregistered: string[] = [];
        responses.forEach(({ error }, i) => {
            if (!error) return;
            if (error.code === UNREGISTERED_CODE) unregistered.push(message.fids[i]);
            else logger.error(`Push refusé par Firebase : ${error.code} ${error.message}`);
        });
        return unregistered;
    };
};

/** Active les push si FIREBASE_SERVICE_ACCOUNT_PATH désigne une clé valide. Ne lève jamais. */
export const initPush = (): void => {
    const path = process.env.FIREBASE_SERVICE_ACCOUNT_PATH;
    if (!path) {
        logger.warn('Push désactivés : FIREBASE_SERVICE_ACCOUNT_PATH absent');
        return;
    }
    try {
        sender = createFirebaseSender(path);
        logger.info('Push activés');
    } catch (error) {
        logger.warn(`Push désactivés : ${error instanceof Error ? error.message : error}`);
    }
};

/** Envoie aux appareils de [recipientId] qui acceptent [preference]. Ne rejette jamais. */
const pushToUser = async (
    recipientId: string,
    preference: 'messages' | 'friends',
    message: Omit<PushMessage, 'fids'>,
): Promise<void> => {
    if (!sender) return;
    try {
        const devices = await Device.find({ user: recipientId, [preference]: true }).select('fid');
        const fids = devices.map(device => device.fid);
        for (let i = 0; i < fids.length; i += BATCH_SIZE) {
            const unregistered = await sender({ ...message, fids: fids.slice(i, i + BATCH_SIZE) });
            if (unregistered.length > 0) {
                await Device.deleteMany({ fid: { $in: unregistered } });
            }
        }
    } catch (error) {
        logger.error(`Échec de l'envoi push : ${error instanceof Error ? error.message : error}`);
    }
};

// Le texte du message n'est volontairement pas transmis : il transiterait par Google.
export const pushPrivateMessage = (p: {
    recipientId: string; senderId: string; senderName: string; roomName: string; isAudio: boolean;
}): Promise<void> =>
    pushToUser(p.recipientId, 'messages', {
        title: p.senderName,
        body: p.isAudio ? 'Nouveau message vocal' : 'Nouveau message',
        tag: p.roomName,
        ttlSeconds: DAY_SECONDS,
        data: { type: 'message', roomName: p.roomName, senderId: p.senderId },
    });

export const pushFriendRequest = (p: {
    recipientId: string; senderId: string; senderName: string;
}): Promise<void> =>
    pushToUser(p.recipientId, 'friends', {
        title: 'Demande d\'ami',
        body: `${p.senderName} veut t'ajouter`,
        tag: `friend_${p.senderId}`,
        ttlSeconds: 7 * DAY_SECONDS,
        data: { type: 'friend_request' },
    });

export const pushFriendAccepted = (p: {
    recipientId: string; friendId: string; friendName: string;
}): Promise<void> =>
    pushToUser(p.recipientId, 'friends', {
        title: 'Demande acceptée',
        body: `${p.friendName} et toi êtes amis`,
        tag: `friend_${p.friendId}`,
        ttlSeconds: 7 * DAY_SECONDS,
        data: { type: 'friend_accepted' },
    });
