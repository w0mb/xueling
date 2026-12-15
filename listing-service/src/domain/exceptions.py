class DomainError(Exception):
    pass


class NotFound(DomainError):
    pass


class Forbidden(DomainError):
    pass


class InvalidStay(DomainError):
    pass


class BookingConflict(DomainError):
    pass
