import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import mongoose from 'mongoose';
import app, { setupRoutes } from '../../app.js';
import Device from '../../models/device.js';
import logger from '../../utils/logger.js';

type TestUser = { id: string; token: string; refreshToken: string };

let mongoServer: MongoMemoryServer;

const registerUser = async (username: string): Promise<TestUser> => {
    const res = await request(app).post('/api/auth/register')
        .send({ username, password: 'password123' });
    const me = await request(app).get('/api/users/me')
        .set('authorization', `Bearer ${res.body.accessToken}`);
    return { id: me.body.user.id, token: res.body.accessToken, refreshToken: res.body.refreshToken };
};

const put = (user: TestUser, body: object) =>
    request(app).put('/api/users/devices').set('authorization', `Bearer ${user.token}`).send(body);

const del = (user: TestUser, body: object) =>
    request(app).delete('/api/users/devices').set('authorization', `Bearer ${user.token}`).send(body);

describe('Appareils push (/api/users/devices)', () => {
    let alice: TestUser;
    let bob: TestUser;

    beforeAll(async () => {
        logger.info = jest.fn();
        logger.error = jest.fn();
        logger.warn = jest.fn();
        setupRoutes(app);
        mongoServer = await MongoMemoryServer.create();
        await mongoose.connect(mongoServer.getUri());
        await Device.init();
        alice = await registerUser('alice');
        bob = await registerUser('bobby');
    });

    afterEach(async () => {
        await Device.deleteMany({});
    });

    afterAll(async () => {
        await mongoose.disconnect();
        await mongoServer.stop();
    });

    it('sans jeton -> 401', async () => {
        expect((await request(app).put('/api/users/devices').send({ fid: 'a', platform: 'web' })).statusCode).toBe(401);
        expect((await request(app).delete('/api/users/devices').send({ fid: 'a' })).statusCode).toBe(401);
    });

    it('première inscription : tout est activé', async () => {
        const res = await put(alice, { fid: 'tel-alice', platform: 'android' });
        expect(res.statusCode).toBe(200);
        expect(res.body).toEqual({ messages: true, friends: true });
        const device = await Device.findOne({ fid: 'tel-alice' });
        expect(device?.user.toString()).toBe(alice.id);
        expect(device?.platform).toBe('android');
    });

    it('réinscription : préférences conservées, lastSeenAt avance', async () => {
        await put(alice, { fid: 'tel-alice', platform: 'android' });
        const off = await put(alice, { fid: 'tel-alice', platform: 'android', messages: false });
        expect(off.body).toEqual({ messages: false, friends: true });
        await Device.updateOne({ fid: 'tel-alice' }, { lastSeenAt: new Date('2026-01-01') });

        const again = await put(alice, { fid: 'tel-alice', platform: 'android' });

        expect(again.body).toEqual({ messages: false, friends: true });
        const device = await Device.findOne({ fid: 'tel-alice' });
        expect(device!.lastSeenAt.getTime()).toBeGreaterThan(Date.now() - 60_000);
    });

    it('changement de compte : l\'appareil passe au nouveau, préférences par défaut', async () => {
        await put(alice, { fid: 'pc', platform: 'web', messages: false, friends: false });
        const res = await put(bob, { fid: 'pc', platform: 'web' });
        expect(res.body).toEqual({ messages: true, friends: true });
        const devices = await Device.find({ fid: 'pc' });
        expect(devices).toHaveLength(1);
        expect(devices[0].user.toString()).toBe(bob.id);
    });

    it('inscriptions simultanées du même appareil : un seul document', async () => {
        const results = await Promise.all(
            Array.from({ length: 5 }, () => put(alice, { fid: 'pc', platform: 'web' })));
        expect(results.map(r => r.statusCode)).toEqual([200, 200, 200, 200, 200]);
        expect(await Device.countDocuments({ fid: 'pc' })).toBe(1);
    });

    it('DELETE retire son appareil, jamais celui d\'un autre', async () => {
        await put(alice, { fid: 'tel-alice', platform: 'android' });
        expect((await del(bob, { fid: 'tel-alice' })).statusCode).toBe(200);
        expect(await Device.countDocuments({ fid: 'tel-alice' })).toBe(1);
        expect((await del(alice, { fid: 'tel-alice' })).statusCode).toBe(200);
        expect(await Device.countDocuments({ fid: 'tel-alice' })).toBe(0);
    });

    it.each([
        ['fid absent', { platform: 'web' }, 'fid'],
        ['fid vide', { fid: '', platform: 'web' }, 'fid'],
        ['fid trop long', { fid: 'x'.repeat(257), platform: 'web' }, 'fid'],
        ['fid objet', { fid: { $ne: null }, platform: 'web' }, 'fid'],
        ['plateforme inconnue', { fid: 'a', platform: 'ios' }, 'platform'],
        ['messages non booléen', { fid: 'a', platform: 'web', messages: 'oui' }, 'messages'],
        ['friends non booléen', { fid: 'a', platform: 'web', friends: 1 }, 'friends'],
    ])('PUT invalide (%s) -> 400 et base inchangée', async (_nom, body, field) => {
        await put(alice, { fid: 'tel-alice', platform: 'android' });
        const res = await put(bob, body);
        expect(res.statusCode).toBe(400);
        expect(res.body.error).toEqual({ message: expect.any(String), field });
        const devices = await Device.find();
        expect(devices).toHaveLength(1);
        expect(devices[0].user.toString()).toBe(alice.id);
    });

    it('DELETE avec un fid objet -> 400, rien n\'est supprimé', async () => {
        await put(alice, { fid: 'tel-alice', platform: 'android' });
        const res = await del(alice, { fid: { $ne: null } });
        expect(res.statusCode).toBe(400);
        expect(await Device.countDocuments()).toBe(1);
    });

    it('expire après 90 jours sans lancement', async () => {
        const indexes = await Device.collection.indexes();
        expect(indexes.find(i => i.key.lastSeenAt)?.expireAfterSeconds).toBe(90 * 86400);
    });

    it('la suppression du compte supprime ses appareils seulement', async () => {
        const carol = await registerUser('carol');
        await put(carol, { fid: 'tel-carol', platform: 'android' });
        await put(alice, { fid: 'tel-alice', platform: 'android' });
        const res = await request(app).delete('/api/auth/delete-account')
            .set('authorization', `Bearer ${carol.token}`).send({ refreshToken: carol.refreshToken });
        expect(res.statusCode).toBe(200);
        expect((await Device.find()).map(d => d.fid)).toEqual(['tel-alice']);
    });
});
