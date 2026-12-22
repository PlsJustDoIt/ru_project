import { parseTrustProxy } from '../app.js';

describe('parseTrustProxy', () => {
    it('par défaut : seul le proxy local est de confiance', () => {
        expect(parseTrustProxy(undefined)).toBe('loopback');
        expect(parseTrustProxy('')).toBe('loopback');
    });

    it('accepte booléens, nombre de sauts et listes de sous-réseaux', () => {
        expect(parseTrustProxy('true')).toBe(true);
        expect(parseTrustProxy('false')).toBe(false);
        expect(parseTrustProxy('2')).toBe(2);
        expect(parseTrustProxy('loopback, 10.0.0.0/8')).toBe('loopback, 10.0.0.0/8');
    });
});
