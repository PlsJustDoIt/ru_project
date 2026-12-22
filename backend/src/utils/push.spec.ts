import { MongoMemoryServer } from 'mongodb-memory-server';
import mongoose from 'mongoose';
import { mkdtempSync, writeFileSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import Device from '../models/device.js';
import logger from './logger.js';
import { initPush, PushMessage, pushFriendAccepted, pushFriendRequest, pushPrivateMessage, setPushSender, toFirebaseMessage } from './push.js';

let mongoServer: MongoMemoryServer;
const bob = new mongoose.Types.ObjectId().toString();
const carol = new mongoose.Types.ObjectId().toString();

const addDevice = (fid: string, user: string, extra: object = {}) =>
    Device.create({ fid, user, platform: 'android', lastSeenAt: new Date(), ...extra });

const messageFromAlice = { recipientId: bob, senderId: 'idAlice', senderName: 'alice', roomName: 'idAlice_idBob', isAudio: false };

describe('push', () => {
    let sent: PushMessage[];

    beforeAll(async () => {
        mongoServer = await MongoMemoryServer.create();
        await mongoose.connect(mongoServer.getUri());
    });

    beforeEach(async () => {
        logger.info = jest.fn();
        logger.warn = jest.fn();
        logger.error = jest.fn();
        await Device.deleteMany({});
        sent = [];
        setPushSender(async (message) => {
            sent.push(message);
            return [];
        });
    });

    afterEach(() => {
        setPushSender(null);
        delete process.env.FIREBASE_SERVICE_ACCOUNT_PATH;
    });

    afterAll(async () => {
        await mongoose.disconnect();
        await mongoServer.stop();
    });

    it('web : un nouveau message de la même conversation alerte de nouveau', () => {
        const { webpush } = toFirebaseMessage({
            fids: ['pc-bob'], title: 'alice', body: 'Nouveau message', tag: 'a_b', ttlSeconds: 60, data: {},
        });
        expect(webpush?.notification).toMatchObject({ tag: 'a_b', renotify: true });
    });

    it('message privé : appareils du destinataire seulement', async () => {
        await addDevice('tel-bob', bob);
        await addDevice('pc-bob', bob, { platform: 'web', friends: false });
        await addDevice('tablette-bob', bob, { messages: false });
        await addDevice('tel-carol', carol);

        await pushPrivateMessage(messageFromAlice);

        expect(sent).toHaveLength(1);
        expect(sent[0].fids.sort()).toEqual(['pc-bob', 'tel-bob']);
        expect(sent[0]).toMatchObject({
            title: 'alice',
            body: 'Nouveau message',
            tag: 'idAlice_idBob',
            ttlSeconds: 86400,
            data: { type: 'message', roomName: 'idAlice_idBob', senderId: 'idAlice' },
        });
    });

    it('message vocal', async () => {
        await addDevice('tel-bob', bob);
        await pushPrivateMessage({ ...messageFromAlice, isAudio: true });
        expect(sent[0].body).toBe('Nouveau message vocal');
    });

    it('demande d\'ami : respecte la préférence « amis »', async () => {
        await addDevice('tel-bob', bob, { messages: false });
        await addDevice('pc-bob', bob, { friends: false });

        await pushFriendRequest({ recipientId: bob, senderId: 'idAlice', senderName: 'alice' });

        expect(sent).toEqual([{
            fids: ['tel-bob'],
            title: 'Demande d\'ami',
            body: 'alice veut t\'ajouter',
            tag: 'friend_idAlice',
            ttlSeconds: 604800,
            data: { type: 'friend_request' },
        }]);
    });

    it('demande acceptée', async () => {
        await addDevice('tel-bob', bob);
        await pushFriendAccepted({ recipientId: bob, friendId: 'idAlice', friendName: 'alice' });
        expect(sent).toEqual([{
            fids: ['tel-bob'],
            title: 'Demande acceptée',
            body: 'alice et toi êtes amis',
            tag: 'friend_idAlice',
            ttlSeconds: 604800,
            data: { type: 'friend_accepted' },
        }]);
    });

    it('aucun appareil : rien n\'est envoyé', async () => {
        await pushPrivateMessage(messageFromAlice);
        expect(sent).toEqual([]);
    });

    it('plus de 500 appareils : envoi par lots', async () => {
        await Device.insertMany(Array.from({ length: 501 }, (_, i) => (
            { fid: `f${i}`, user: bob, platform: 'web', lastSeenAt: new Date() })));
        await pushPrivateMessage(messageFromAlice);
        expect(sent.map(m => m.fids.length)).toEqual([500, 1]);
    });

    it('oublie les appareils désinscrits', async () => {
        await addDevice('mort', bob);
        await addDevice('vivant', bob);
        setPushSender(async () => ['mort']);
        await pushPrivateMessage(messageFromAlice);
        expect((await Device.find()).map(d => d.fid)).toEqual(['vivant']);
    });

    it('Firebase en panne : ne rejette pas, journalise, garde les appareils', async () => {
        await addDevice('tel-bob', bob);
        setPushSender(async () => {
            throw new Error('Firebase KO');
        });
        await expect(pushPrivateMessage(messageFromAlice)).resolves.toBeUndefined();
        expect(logger.error).toHaveBeenCalled();
        expect(await Device.countDocuments()).toBe(1);
    });

    it('push désactivés : rien, sans erreur', async () => {
        await addDevice('tel-bob', bob);
        setPushSender(null);
        await expect(pushPrivateMessage(messageFromAlice)).resolves.toBeUndefined();
        expect(logger.error).not.toHaveBeenCalled();
    });

    describe('initPush', () => {
        it.each([
            ['variable absente', undefined],
            ['fichier introuvable', '/nulle/part.json'],
            ['fichier illisible', join(mkdtempSync(join(tmpdir(), 'push-')), 'cle.json')],
        ])('%s : avertit sans lever', (nom, path) => {
            if (nom === 'fichier illisible') writeFileSync(path!, 'pas du json');
            if (path) process.env.FIREBASE_SERVICE_ACCOUNT_PATH = path;
            expect(() => initPush()).not.toThrow();
            expect(logger.warn).toHaveBeenCalledTimes(1);
        });
    });
});
