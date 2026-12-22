import { Request, Response } from 'express';
import logger from '../../utils/logger.js';
import { registerDevice, removeDevice } from './device.service.js';

const FID_MAX_LENGTH = 256;

const isValidFid = (fid: unknown): fid is string =>
    typeof fid === 'string' && fid.length > 0 && fid.length <= FID_MAX_LENGTH;

const isOptionalBoolean = (value: unknown): value is boolean | undefined =>
    value === undefined || typeof value === 'boolean';

const badRequest = (res: Response, field: string) =>
    res.status(400).json({ error: { message: `Invalid ${field}`, field } });

const putDevice = async (req: Request, res: Response) => {
    const { fid, platform, messages, friends } = req.body ?? {};
    if (!isValidFid(fid)) return badRequest(res, 'fid');
    if (platform !== 'android' && platform !== 'web') return badRequest(res, 'platform');
    if (!isOptionalBoolean(messages)) return badRequest(res, 'messages');
    if (!isOptionalBoolean(friends)) return badRequest(res, 'friends');
    try {
        const preferences = await registerDevice(req.user.id, { fid, platform, messages, friends });
        return res.json({ messages: preferences.messages, friends: preferences.friends });
    } catch (err: unknown) {
        logger.error('Could not register device : ' + err);
        return res.status(500).json({ error: 'An error has occured' });
    }
};

const deleteDevice = async (req: Request, res: Response) => {
    const { fid } = req.body ?? {};
    if (!isValidFid(fid)) return badRequest(res, 'fid');
    try {
        await removeDevice(req.user.id, fid);
        return res.json({ message: 'Device removed' });
    } catch (err: unknown) {
        logger.error('Could not remove device : ' + err);
        return res.status(500).json({ error: 'An error has occured' });
    }
};

export { putDevice, deleteDevice };
