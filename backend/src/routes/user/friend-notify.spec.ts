import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import mongoose from 'mongoose';
import app, { setupRoutes } from '../../app.js';
import Device from '../../models/device.js';
import FriendRequest from '../../models/friendsRequest.js';
import User from '../../models/user.js';
import logger from '../../utils/logger.js';
import { PushMessage, setPushSender } from '../../utils/push.js';
import { socketHandler } from '../../utils/socket.js';

type TestUser = { id: string; name: string; token: string };

let mongoServer: MongoMemoryServer;

const registerUser = async (name: string): Promise<TestUser> => {
    const res = await request(app).post('/api/auth/register').send({ username: name, password: 'password123' });
    const me = await request(app).get('/api/users/me').set('authorization', `Bearer ${res.body.accessToken}`);
    return { id: me.body.user.id, name, token: res.body.accessToken };
};

const post = (user: TestUser, path: string, body: object) =>
    request(app).post(`/api/users/${path}`).set('authorization', `Bearer ${user.token}`).send(body);

/** Laisse partir les push, volontairement non attendus par les requêtes. */
const settle = () => new Promise(resolve => setTimeout(resolve, 50));

describe('Prévenir des demandes d\'ami', () => {
    let alice: TestUser;
    let bob: TestUser;
    let emit: jest.SpyInstance;
    let sent: PushMessage[];

    beforeAll(async () => {
        logger.info = jest.fn();
        logger.error = jest.fn();
        logger.warn = jest.fn();
        setupRoutes(app);
        mongoServer = await MongoMemoryServer.create();
        await mongoose.connect(mongoServer.getUri());
        alice = await registerUser('alice');
        bob = await registerUser('bobby');
        await Device.create({ fid: 'tel-alice', user: alice.id, platform: 'android', lastSeenAt: new Date() });
        await Device.create({ fid: 'tel-bob', user: bob.id, platform: 'android', lastSeenAt: new Date() });
    });

    beforeEach(async () => {
        await FriendRequest.deleteMany({});
        await User.updateMany({}, { friends: [] });
        emit = jest.spyOn(socketHandler, 'emitToUser').mockImplementation(() => undefined);
        sent = [];
        setPushSender(async (message) => {
            sent.push(message);
            return [];
        });
    });

    afterEach(() => {
        emit.mockRestore();
        setPushSender(null);
    });

    afterAll(async () => {
        await mongoose.disconnect();
        await mongoServer.stop();
    });

    const pushes = () => sent.map(({ fids, data, body }) => ({ fids, type: data.type, body }));

    it('demande : le destinataire est prévenu', async () => {
        expect((await post(alice, 'send-friend-request', { username: bob.name })).statusCode).toBe(200);
        await settle();
        expect(emit.mock.calls).toEqual([['notify_friend', bob.id, { type: 'request', username: 'alice' }]]);
        expect(pushes()).toEqual([{ fids: ['tel-bob'], type: 'friend_request', body: 'alice veut t\'ajouter' }]);
    });

    it('acceptation : le demandeur est prévenu', async () => {
        const friendRequest = await FriendRequest.create({ sender: alice.id, receiver: bob.id });
        expect((await post(bob, 'accept-friend-request', { requestId: friendRequest.id })).statusCode).toBe(200);
        await settle();
        expect(emit.mock.calls).toEqual([['notify_friend', alice.id, { type: 'accepted', username: 'bobby' }]]);
        expect(pushes()).toEqual([{ fids: ['tel-alice'], type: 'friend_accepted', body: 'bobby et toi êtes amis' }]);
    });

    it('demande croisée : l\'auteur de la première apprend qu\'elle est acceptée', async () => {
        await FriendRequest.create({ sender: alice.id, receiver: bob.id });
        expect((await post(bob, 'send-friend-request', { username: alice.name })).statusCode).toBe(200);
        await settle();
        expect(emit.mock.calls).toEqual([['notify_friend', alice.id, { type: 'accepted', username: 'bobby' }]]);
        expect(pushes()).toEqual([{ fids: ['tel-alice'], type: 'friend_accepted', body: 'bobby et toi êtes amis' }]);
    });

    it('refus et demande en double : personne n\'est prévenu', async () => {
        const friendRequest = await FriendRequest.create({ sender: alice.id, receiver: bob.id });
        expect((await post(alice, 'send-friend-request', { username: bob.name })).statusCode).toBe(400);
        expect((await post(bob, 'decline-friend-request', { requestId: friendRequest.id })).statusCode).toBe(200);
        await settle();
        expect(emit).not.toHaveBeenCalled();
        expect(sent).toEqual([]);
    });
});
