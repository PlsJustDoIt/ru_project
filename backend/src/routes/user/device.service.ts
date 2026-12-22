import Device, { DevicePlatform, IDevice } from '../../models/device.js';

type DeviceRegistration = {
    fid: string;
    platform: DevicePlatform;
    messages?: boolean;
    friends?: boolean;
};
type DevicePreferences = Pick<IDevice, 'messages' | 'friends'>;

const DUPLICATE_KEY = 11000;

const upsertDevice = async (userId: string, registration: DeviceRegistration): Promise<DevicePreferences> => {
    const { fid, platform, messages, friends } = registration;
    const preferences = {
        ...(messages !== undefined && { messages }),
        ...(friends !== undefined && { friends }),
    };
    const common = { platform, lastSeenAt: new Date() };

    // Déjà à cet utilisateur : on ne touche qu'aux préférences fournies.
    const known = await Device.findOneAndUpdate(
        { fid, user: userId },
        { $set: { ...common, ...preferences } },
        { new: true },
    );
    if (known) return known;

    // Nouvel appareil, ou repris d'un autre compte : préférences par défaut.
    const claimed = await Device.findOneAndUpdate(
        { fid },
        { $set: { ...common, user: userId, messages: true, friends: true, ...preferences } },
        { new: true, upsert: true },
    );
    return claimed;
};

/** Inscrit l'appareil au nom de [userId] ; renvoie ses préférences. */
const registerDevice = async (userId: string, registration: DeviceRegistration): Promise<DevicePreferences> => {
    let device: DevicePreferences;
    try {
        device = await upsertDevice(userId, registration);
    } catch (error) {
        // Deux inscriptions simultanées du même appareil : l'autre l'a créé.
        if ((error as { code?: number }).code !== DUPLICATE_KEY) throw error;
        device = await upsertDevice(userId, registration);
    }
    return { messages: device.messages, friends: device.friends };
};

const removeDevice = async (userId: string, fid: string): Promise<void> => {
    await Device.deleteOne({ fid, user: userId });
};

const removeUserDevices = async (userId: string): Promise<void> => {
    await Device.deleteMany({ user: userId });
};

export { registerDevice, removeDevice, removeUserDevices };
