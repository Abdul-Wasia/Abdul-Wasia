import ipaddress
import os


_PRIVATE_IPV4_NETWORKS = tuple(
    ipaddress.ip_network(network)
    for network in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16')
)
_TRUE_VALUES = {'1', 'true', 'yes', 'on'}


def resolve_development_bind(debug, environment=None):
    """Return a loopback bind by default or a validated private LAN bind."""
    env = os.environ if environment is None else environment
    lan_mode = env.get('SCHOOLSYNC_LAN_MODE', '').strip().lower() in _TRUE_VALUES
    if not lan_mode:
        return '127.0.0.1', False

    if debug:
        raise RuntimeError('Set DEBUG=false before enabling LAN development mode.')

    configured_host = env.get('SCHOOLSYNC_LAN_HOST', '').strip()
    try:
        address = ipaddress.ip_address(configured_host)
    except ValueError as error:
        raise RuntimeError(
            'SCHOOLSYNC_LAN_HOST must be an IPv4 address on a trusted private network.'
        ) from error

    if address.version != 4 or not any(
        address in network for network in _PRIVATE_IPV4_NETWORKS
    ):
        raise RuntimeError(
            'SCHOOLSYNC_LAN_HOST must be an IPv4 address on a trusted private network.'
        )

    return str(address), True
