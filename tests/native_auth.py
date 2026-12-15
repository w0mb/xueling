"""Run via docker compose exec -T auth-service python - < tests/native_auth.py.

Uses disposable identities and a process-local Google key fixture in the test stack.
"""
from time import time
from uuid import uuid4
import secrets

import httpx
import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from src.main import app
from shared.oidc import KeySet


def check():
    private = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    public = jwt.algorithms.RSAAlgorithm.to_jwk(private.public_key(), as_dict=True)
    google_id = 'test.apps.googleusercontent.com'
    subject = uuid4().hex

    def jwks(request):
        return httpx.Response(200, json={"keys": [dict(public, kid="test", alg="RS256")]})

    def signed(**changes):
        claims = dict(iss='https://accounts.google.com', sub=subject, aud=google_id,
                      iat=int(time()), exp=int(time()) + 60)
        return jwt.encode(claims | changes, private, algorithm='RS256', headers={'kid':'test'})

    with TestClient(app) as client:
        native = app.state.native
        native.google_id = google_id
        native.google_keys = KeySet('https://test.invalid/jwks',
                                    httpx.AsyncClient(transport=httpx.MockTransport(jwks)))

        def login_google(status=200, **changes):
            response = client.post('/auth/google', json={'id_token':signed(**changes)})
            assert response.status_code == status, response.status_code
            return response.json()

        def account(tokens):
            headers = {'Authorization':'Bearer ' + tokens['access_token']}
            response = client.get('/auth/me', headers=headers)
            assert response.status_code == 200
            assert client.delete('/auth/session', headers=headers).status_code == 204
            refresh = {'refresh_token':tokens['refresh_token']}
            assert client.post('/auth/refresh', json=refresh).status_code == 401
            return response.json()['user_id']

        login_google(401, aud='other')
        login_google(401, exp=1)
        login_google(401, iss='https://other.invalid')
        uid = account(login_google())
        assert uid == account(login_google())
        assert uid != account(login_google(sub=uuid4().hex))
        data = {'email':subject+'@example.org','password':secrets.token_urlsafe(24)}
        created = client.post('/auth/register', json=data)
        assert created.status_code == 201
        assert client.post('/auth/register', json=data).status_code == 409
        assert client.post('/auth/login', json=dict(data, password='incorrect')).status_code == 401
        assert account(created.json()) == account(client.post('/auth/login', json=data).json())
        print('Native accounts, Google ID token validation, session revocation OK')


if __name__ == '__main__':
    check()
