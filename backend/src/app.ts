import express, { Express } from 'express';
import cors from 'cors';
import compression from 'compression';
import helmet from 'helmet';
import { join } from 'path';
import { isProduction, rootDir } from './config.js';
import logger from './utils/logger.js';
import rateLimit, { ipKeyGenerator } from 'express-rate-limit';
import routes from './routes/routes.js';

const app = express();

// Derrière nginx (même machine) : sans `trust proxy`, req.ip vaut 127.0.0.1
// pour tout le monde et les rate limiters partagent un seul compteur (10 échecs
// de login bloqueraient tous les utilisateurs). 'loopback' : X-Forwarded-For
// n'est cru que si la requête vient du nginx local, donc un client qui
// atteindrait le port directement ne peut pas falsifier son IP.
// Surcharge possible via TRUST_PROXY.
const parseTrustProxy = (value: string | undefined): boolean | number | string => {
    if (value === undefined || value === '') return 'loopback';
    if (value === 'true') return true;
    if (value === 'false') return false;
    const asNumber = Number(value);
    return Number.isInteger(asNumber) ? asNumber : value;
};
app.set('trust proxy', parseTrustProxy(process.env.TRUST_PROXY));

// CORS : en production, restreindre aux origines explicitement autorisées
// (CORS_ORIGINS, séparées par des virgules). L'app mobile n'envoie pas d'en-tête
// Origin et n'est donc pas impactée ; CORS ne concerne ici que le navigateur.
const corsOrigins = process.env.CORS_ORIGINS?.split(',').map(o => o.trim()).filter(Boolean);
const corsOptions = isProduction && corsOrigins && corsOrigins.length > 0
    ? { origin: corsOrigins }
    : {}; // dev : réflexion de l'origine (comportement par défaut de cors())

// Middleware setup
app.use(helmet({ contentSecurityPolicy: false }));
app.use(express.json());
app.use(cors(corsOptions));
app.use(compression());

// Rate limiting. Sur le wifi du campus, beaucoup d'étudiants partagent la même
// IP publique : les plafonds par IP doivent absorber plusieurs dizaines
// d'utilisateurs simultanés.
const limiter = rateLimit({
    windowMs: 1 * 60 * 1000, // 1 minute
    limit: 600, // par IP
    standardHeaders: 'draft-7', // draft-6: `RateLimit-*` headers; draft-7: combined `RateLimit` header
    legacyHeaders: false, // Disable the `X-RateLimit-*` headers.
    handler: (req, res) => {
        logger.error('Too many requests, please try again later.');
        return res.status(429).json({ error: 'Too many requests, please try again later.' });
    },
});

const createAuthLimiter = (options: { limit: number; perAccount?: boolean; onlyFailures?: boolean }) => rateLimit({
    windowMs: 15 * 60 * 1000, // 15 minutes
    limit: options.limit,
    skipSuccessfulRequests: options.onlyFailures ?? false,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    keyGenerator: (req) => {
        const ip = ipKeyGenerator(req.ip ?? '');
        return options.perAccount ? `${ip}|${String(req.body?.username ?? '').toLowerCase()}` : ip;
    },
    handler: (req, res) => {
        logger.error(`Too many auth attempts from ${req.ip}`);
        return res.status(429).json({ error: 'Too many attempts, please try again later.' });
    },
});

// Anti-brute-force : seuls les échecs comptent, 10 par compte visé, avec un
// plafond par IP contre l'essai d'un même mot de passe sur beaucoup de comptes.
app.use('/api/auth/login',
    createAuthLimiter({ limit: 100, onlyFailures: true }),
    createAuthLimiter({ limit: 10, onlyFailures: true, perAccount: true }));
app.use('/api/auth/register', createAuthLimiter({ limit: 50 }));

app.use(limiter);

app.get('/test-socket', (req, res) => {
    return res.sendFile(join(rootDir, 'public', 'socket-test.html'));
});

const setupRoutes = (app: Express) => {
    app.use(routes);
};

export default app;
export { setupRoutes, parseTrustProxy };
