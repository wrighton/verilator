// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define STRINGIFY(x) `"x`"
// verilog_format: on

// $fgets reads as many characters as the variable has whole bytes

module t;

  logic [3:0] w4;
  logic [11:0] w12;
  logic [20:0] w21;
  logic [68:0] w69;
  logic [71:0] w72;
  string filename = {`STRINGIFY(`TEST_OBJ_DIR), "/chars.dat"};
  int fd;

  initial begin
    fd = $fopen(filename, "w");
    $fwrite(fd, "ABCDEFGHIJKLMNO");
    $fclose(fd);

    fd = $fopen(filename, "r");
    w12 = '1;
    `checkh($fgets(w12, fd), 1);
    `checkh(w12, 12'h041);
    w21 = '1;
    `checkh($fgets(w21, fd), 2);
    `checkh(w21, 21'h4243);
    w69 = '1;
    `checkh($fgets(w69, fd), 8);
    `checkh(w69, 69'h4445464748494a4b);
    // Without a whole byte nothing is read
    w4 = 4'h9;
    `checkh($fgets(w4, fd), 0);
    `checkh(w4, 4'h9);
    `checkh($fgets(w72, fd), 4);
    `checkh(w72, 72'h4c4d4e4f);
    $fclose(fd);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
