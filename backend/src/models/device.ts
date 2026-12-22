import { Schema, Types, model } from 'mongoose';

type DevicePlatform = 'android' | 'web';

/** Appareil (téléphone ou navigateur) à prévenir par notification push. */
interface IDevice {
    _id: Types.ObjectId;
    /** Identifiant d'installation Firebase, propre à l'appareil. */
    fid: string;
    user: Types.ObjectId;
    platform: DevicePlatform;
    /** Notifications acceptées sur cet appareil. */
    messages: boolean;
    friends: boolean;
    lastSeenAt: Date;
}

const DEVICE_TTL_SECONDS = 90 * 24 * 60 * 60;

const DeviceSchema = new Schema<IDevice>({
    fid: { type: String, required: true, unique: true },
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    platform: { type: String, enum: ['android', 'web'], required: true },
    messages: { type: Boolean, default: true },
    friends: { type: Boolean, default: true },
    lastSeenAt: { type: Date, required: true },
});

// Appareil jamais rouvert depuis 90 jours : oublié.
DeviceSchema.index({ lastSeenAt: 1 }, { expireAfterSeconds: DEVICE_TTL_SECONDS });

const Device = model<IDevice>('Device', DeviceSchema);

export default Device;
export { IDevice, DevicePlatform };
