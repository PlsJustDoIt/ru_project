import mongoose from 'mongoose';
import request from 'supertest';
import { MongoMemoryServer } from 'mongodb-memory-server';
import app, { setupRoutes } from '../../app.js';
import logger from '../../utils/logger.js';

// En production l'API est derrière nginx : toutes les requêtes arrivent du
// loopback avec l'IP réelle dans X-Forwarded-For. Le rate limiting doit
// compter par client réel, pas globalement.
let mongoServer: MongoMemoryServer;
describe('rate limiting derrière reverse proxy', () => {
    beforeAll(async () => {
        logger.info = jest.fn();
        logger.error = jest.fn();
        mongoServer = await MongoMemoryServer.create();
        await mongoose.connect(mongoServer.getUri());
        setupRoutes(app);
    });

    afterAll(async () => {
        await mongoose.disconnect();
        await mongoServer.stop();
        jest.restoreAllMocks();
    });

    const failedLogin = (ip: string, username = 'inconnu') => request(app)
        .post('/api/auth/login')
        .set('X-Forwarded-For', ip)
        .send({ username, password: 'mauvais-mdp' });

    it('bloque un client après 10 tentatives sans bloquer les autres', async () => {
        for (let i = 0; i < 10; i++) {
            const res = await failedLogin('203.0.113.1');
            expect(res.statusCode).not.toEqual(429);
        }
        expect((await failedLogin('203.0.113.1')).statusCode).toEqual(429);

        // Un autre utilisateur derrière le même nginx n'est pas impacté.
        expect((await failedLogin('203.0.113.2')).statusCode).not.toEqual(429);
    });

    // Wifi du campus : des dizaines d'étudiants sortent par la même IP publique.
    it('les échecs sur un compte ne bloquent pas les autres comptes de la même IP', async () => {
        const campus = '203.0.113.10';
        for (let i = 0; i < 11; i++) await failedLogin(campus, 'etourdi');
        expect((await failedLogin(campus, 'etourdi')).statusCode).toEqual(429);
        expect((await failedLogin(campus, 'voisin')).statusCode).toEqual(401);
    });

    it('les connexions réussies ne consomment pas le quota', async () => {
        const campus = '203.0.113.11';
        const credentials = { username: 'habitue', password: 'motdepasse' };
        await request(app).post('/api/auth/register').set('X-Forwarded-For', campus).send(credentials);
        for (let i = 0; i < 12; i++) {
            const res = await request(app).post('/api/auth/login').set('X-Forwarded-For', campus).send(credentials);
            expect(res.statusCode).toEqual(200);
        }
    });

    it('plafonne les échecs par IP, même en changeant de compte', async () => {
        const attaquant = '203.0.113.12';
        for (let i = 0; i < 100; i++) await failedLogin(attaquant, `cible${i}`);
        expect((await failedLogin(attaquant, 'cible-suivante')).statusCode).toEqual(429);
    });

    it('laisse plusieurs utilisateurs de la même IP naviguer en même temps', async () => {
        const campus = '203.0.113.13';
        for (let i = 0; i < 100; i++) {
            const res = await request(app).get('/api/health').set('X-Forwarded-For', campus);
            expect(res.statusCode).toEqual(200);
        }
    });

    it('ne fait confiance à X-Forwarded-For que depuis le loopback', async () => {
        const res = await request(app).get('/api/health').set('X-Forwarded-For', '198.51.100.7');
        expect(res.statusCode).toEqual(200);
        expect(app.get('trust proxy fn')('127.0.0.1', 0)).toBe(true);
        expect(app.get('trust proxy fn')('198.51.100.7', 0)).toBe(false);
    });
});
