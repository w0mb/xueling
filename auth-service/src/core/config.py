from shared.core import Settings


class AuthSettings(Settings):
    database_url: str
    google_client_id: str = ""
    signing_key_path: str = "/var/lib/xueling/signing.pem"
