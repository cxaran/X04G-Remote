"""Create a first X04G bridge profile in the current Linux user's private directory."""
import getpass
import hmac
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import stat
import sys
import warnings


DEFAULT = "192.168.0.0/24"
PRIVATE = tuple(ipaddress.IPv4Network(cidr) for cidr in
                ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
FILENAME = "config.json"


def target(cidr, ip, mac, domain):
    try:
        network = ipaddress.IPv4Network(cidr, strict=True)
        address = ipaddress.IPv4Address(ip)
    except ValueError:
        raise ValueError("Revisa la dirección IPv4 del equipo y el CIDR de la LAN.") from None
    if (str(network) != cidr or network.prefixlen > 30
            or not any(network.subnet_of(block) for block in PRIVATE)):
        raise ValueError("Indica una subred IPv4 privada en formato CIDR con hosts utilizables.")
    if (str(address) != ip or address not in network
            or address in (network.network_address, network.broadcast_address)):
        raise ValueError("La IP del L20 debe ser una dirección de equipo de esa subred.")
    mac = mac.lower()
    if (not re.fullmatch(r"(?:[0-9a-f]{2}:){5}[0-9a-f]{2}", mac)
            or mac == "00:00:00:00:00:00" or int(mac[:2], 16) & 1):
        raise ValueError("Usa la MAC unicast del L20 con seis pares hexadecimales.")
    name = domain.lower()
    labels = name.split(".")
    if (not domain.isascii() or len(name) > 253 or len(labels) < 2
            or not all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", x) for x in labels)
            or not re.fullmatch("[a-z]{2,63}", labels[-1])
            or labels[-1] in {"local", "localhost", "lan", "localdomain", "internal", "home", "onion"}
            or labels[-2:] == ["home", "arpa"]):
        raise ValueError("Usa solo el dominio DNS público, sin esquema, puerto ni ruta.")
    result = {"ip": ip, "mac": mac, "legacy_host": name}
    # Omission preserves the original 0.9.0 format for its fixed LAN.
    if cidr != DEFAULT:
        result["network"] = cidr
    return result


def profile(destination, device_id, secret):
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", device_id) or len(secret) != 16:
        raise ValueError("Comprueba el ID del dispositivo y la clave local de 16 bytes.")
    config = destination.copy()
    for direction in ("request", "response"):
        legacy = f"X04G-L20-1|{destination['legacy_host']}|{direction}|{device_id}"
        current = f"X04G-L20-2|{direction}|{device_id}"
        config[direction] = hmac.digest(secret, legacy.encode("utf-8"), "sha256").hex()
        config[direction + "2"] = hmac.digest(secret, current.encode("utf-8"), "sha256").hex()
    return config


def prompt():
    cidr = input(f"Subred de casa en CIDR [{DEFAULT}] > ").strip() or DEFAULT
    ip = input("Dirección IPv4 actual del L20 > ").strip()
    mac = input("Dirección MAC del L20 > ").strip()
    host = input("Dominio público del puente > ").strip()
    device = target(cidr, ip, mac, host)
    # Refuse to continue if getpass cannot turn off terminal echo.
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        identifier = getpass.getpass("ID del dispositivo (oculto) > ")
        key = getpass.getpass("Clave local (oculta) > ").encode("utf-8")
        repeat = getpass.getpass("Repite la clave local > ").encode("utf-8")
    if not hmac.compare_digest(key, repeat):
        raise ValueError("Las claves introducidas no coinciden.")
    return profile(device, identifier, key)


def store(folder, config):
    """Publish a complete mode-0600 file, never replacing an existing name."""
    temp = ".setup-" + secrets.token_hex(16)
    fd = os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=folder)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(config, stream, separators=(",", ":"))
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.link(temp, FILENAME, src_dir_fd=folder, dst_dir_fd=folder, follow_symlinks=False)
    finally:
        os.unlink(temp, dir_fd=folder)
    os.fsync(folder)


def install(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(folder)
        if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
            raise ValueError("El directorio del puente debe ser tuyo y tener permisos 0700.")
        try:
            os.stat(FILENAME, dir_fd=folder, follow_symlinks=False)
        except FileNotFoundError:
            store(folder, prompt())
        else:
            raise FileExistsError()
    finally:
        os.close(folder)


def main():
    if len(sys.argv) != 1 or sys.platform != "linux" or not sys.stdin.isatty():
        print("Ejecuta configure.py en una terminal Linux sin argumentos.", file=sys.stderr)
        return 2
    old_mask = os.umask(0o077)
    try:
        install(Path.home() / ".local/share/x04g-l20")
    except FileExistsError:
        print("Ya hay una configuración. El instalador no reemplaza archivos.", file=sys.stderr)
    except (KeyboardInterrupt, EOFError, getpass.GetPassWarning):
        print("Configuración cancelada. Usa una terminal con entrada oculta.", file=sys.stderr)
    except (UnicodeError, OSError):
        print("Revisa la terminal, los permisos y el almacenamiento del directorio privado.", file=sys.stderr)
    except ValueError as error:
        print(error, file=sys.stderr)
    else:
        print("Configuración creada en ~/.local/share/x04g-l20/config.json. El servicio sigue sin cambios.")
        return 0
    finally:
        os.umask(old_mask)
    return 1


if __name__ == "__main__":
    sys.exit(main())
