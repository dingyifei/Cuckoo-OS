"""Stock 1.0.7.22 switches the flash window off at every start, and our build must leave that alone.

While the window is on, a write to one copy of the installer can land in the copy in use. A new flash from a running TMG
build on 1.0.7.22 is allowed without asking which copy is in use, and that is right only because the main firmware turns
the window off each time it starts. So this test fails if one byte of the start area differs from stock.

The start area is the AP from its first byte to the end of the last block that the start code copies to RAM. It holds the
start function with the call, the function it calls, its code that runs from RAM, the helpers that ask for and clear the
window bit, the address table they use, and the loops that copy the code. The stock bytes are pinned by their SHA-256, and
the way from the start function to the write that clears the bit is read from them, so the pin is known to cover it.

  python3 -I firmware/tests/window_off_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP>
"""
from pathlib import Path
import argparse
import hashlib
import struct
import sys
import zipfile

# Addresses of this test only, checked by the pin below: separate digits, as in new_only_test.py, so the rebase table needn't list them.
FLASH, END = 0x1019_0000, 0x101d_0e18
STOCK_AP = '65a125b69a6cc8dd72a9e63fb5ca2933db82ec0e29a735fe2bfdead382f836ed'
START_AREA = '527221bce34fcf9cff43bb4ce9874d54bfced275a23246cacc39f61c1ca5f619'
START, CALL, VENEER, RAM_CODE = 0x1019_069c, 0x1019_06be, 0x1019_6878, 0x113890
COPY_FROM, COPY_TO, COPY_END = 0x1019_0408, 0x1019_0410, 0x1019_040c   # the copy loop's literals: source, RAM address, source end
IS_ON, CLEAR = 0x1019_645c, 0x1019_6440
# In the RAM code: the call, the wrapper in flash that its jump goes to, the branch in the wrapper, and the helper.
WAYS = ((0x1138aa, 0x1019_643a, 0x1019_643a, IS_ON), (0x113910, 0x1019_6430, 0x1019_6432, CLEAR))
# The helper that clears: LDR R3,[R0,#0xb0]; BIC R3,R3,R2; STR R3,[R0,#0xb0], with R2 = 2 << window number.
CLEARING = (0x1019_644a, bytes.fromhex('d0f8b03023ea0203c0f8b030'))
LAST_COPY_END = 0x1019_0590                    # the literal that ends the last start-up copy


def word(ap, at):
    return struct.unpack_from('<I', ap, at - FLASH)[0]


def branch(code, at, address):
    """The target of the BL or B.W at code[at], which runs at address."""
    a, b = struct.unpack_from('<HH', code, at)
    assert a & 0xf800 == 0xf000 and b & 0x9000 == 0x9000, 'no BL or B.W at %#x' % address
    s, j1, j2 = a >> 10 & 1, b >> 13 & 1, b >> 11 & 1
    offset = (1 - (j1 ^ s)) << 23 | (1 - (j2 ^ s)) << 22 | (a & 0x3ff) << 12 | (b & 0x7ff) << 1
    return address + 4 + offset - (s << 24)


def check_stock(ap):
    """The pinned area is stock's, and the way to the clearing write lies in it."""
    assert hashlib.sha256(ap).hexdigest() == STOCK_AP, 'not the stock 1.0.7.22 AP'
    assert hashlib.sha256(ap[:END - FLASH]).hexdigest() == START_AREA
    assert word(ap, LAST_COPY_END) == END
    assert START < CALL < START + 0x36 and branch(ap, CALL - FLASH, CALL) == VENEER
    assert ap[VENEER - FLASH:VENEER - FLASH + 4] == b'\x5f\xf8\x00\xf0' and word(ap, VENEER + 4) == RAM_CODE | 1   # LDR.W PC, [PC]
    source, ram, end = word(ap, COPY_FROM), word(ap, COPY_TO), word(ap, COPY_END)
    assert source + RAM_CODE - ram == FLASH + 0x1a480 and FLASH < source < end < END
    for call, wrapper, jump, helper in WAYS:
        at = source + call - ram
        assert source <= at < end
        stub = source + branch(ap, at - FLASH, call) - ram    # a jump in RAM back to the wrapper in flash
        assert source <= stub < end and ap[stub - FLASH:stub - FLASH + 4] == b'\x5f\xf8\x00\xf0' and word(ap, stub + 4) == wrapper | 1
        assert branch(ap, jump - FLASH, jump) == helper
    assert ap[CLEARING[0] - FLASH:].startswith(CLEARING[1])


def check(built, stock):
    """Fails on the first byte of the start area that isn't stock's."""
    assert len(built) >= len(stock), 'the built AP is shorter than stock'
    for at in range(END - FLASH):
        if built[at] != stock[at]:
            raise AssertionError('start area changed at %#x: stock %02x, built %02x' % (FLASH + at, stock[at], built[at]))


def refused(built, stock, address):
    changed = bytearray(built)
    changed[address - FLASH] ^= 1
    try:
        check(bytes(changed), stock)
    except AssertionError as error:
        return '%#x' % address in str(error)
    return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--zip', type=Path, required=True)
    parser.add_argument('--stock', type=Path, required=True)
    args = parser.parse_args()
    built, stock = (zipfile.ZipFile(p).read('nuttx_ap.bin') for p in (args.zip, args.stock))
    check_stock(stock)
    check(built, stock)
    assert built != stock, 'the built AP is stock: nothing was tested'
    # One changed byte in each part must fail, at that byte: the call, the function it calls, the RAM code, both helpers,
    # their table, the copy loop, and the first and last byte of the area.
    for address in (CALL, VENEER + 4, FLASH + 0x1a480, IS_ON, CLEAR + 0x12, word(stock, IS_ON + 0x18), COPY_FROM, FLASH, END - 1):
        assert refused(built, stock, address), 'a changed byte at %#x passed' % address
    print('PASS window off: %d bytes from %#x to %#x are stock 1.0.7.22 in the built AP; 9 changed bytes refused' % (END - FLASH, FLASH, END))
    return 0


if __name__ == '__main__':
    sys.exit(main())
