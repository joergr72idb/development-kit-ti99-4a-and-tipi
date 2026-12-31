# The start of a TI-99/4A cartridge at >6000. @NAME@ is what the console's menu shows (tools/ticc.sh).
  byte 0xAA, 0x01, 0x00, 0x00
  data 0x0000            # power-up list: none
  data program_record    # program list
  data 0x0000            # device list: none
  data 0x0000            # subprogram list: none
program_record:
  data 0x0000            # no second program
  data _start            # libti99ALL's crt0_ea5
  nstring "@NAME@"
  even
