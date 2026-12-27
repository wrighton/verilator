// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: %m: got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module Check #(
    parameter int WIDTH = 1
);
  logic [WIDTH-1:0] x;
  logic [WIDTH+7:0] part;
  // Which characters stay if the text is too long is not checked
  localparam bit FITS = WIDTH >= 200;
  logic [WIDTH-1:0] due = WIDTH'("No such file or directory");
  task run(input int fd);
    x = '0;
    `checkh($ferror(fd, x), 2);
    if (FITS) `checkh({8'd0, x}, {8'd0, due});
    `checkh({8'd0, x} >> WIDTH, 0);
    part = '1;
    `checkh($ferror(fd, part[WIDTH+2:3]), 2);
    if (FITS) `checkh(part, {5'h1f, due, 3'h7});
    `checkh(part[2:0], 3'h7);
    `checkh(part[WIDTH+7:WIDTH+3], 5'h1f);
    part = '1;
    `checkh($ferror(fd, part[WIDTH-1:0]), 2);
    if (FITS) `checkh(part, {8'hff, due});
    `checkh(part[WIDTH+7:WIDTH], 8'hff);
  endtask
endmodule

module t;
  int fd;
  Check #(.WIDTH(7)) w7 ();
  Check #(.WIDTH(8)) w8 ();
  Check #(.WIDTH(12)) w12 ();
  Check #(.WIDTH(16)) w16 ();
  Check #(.WIDTH(20)) w20 ();
  Check #(.WIDTH(32)) w32 ();
  Check #(.WIDTH(40)) w40 ();
  Check #(.WIDTH(64)) w64 ();
  Check #(.WIDTH(70)) w70 ();
  Check #(.WIDTH(192)) w192 ();
  Check #(.WIDTH(205)) w205 ();
  initial begin
    fd = $fopen("DOES_NOT_EXIST", "r");
    w7.run(fd);
    w8.run(fd);
    w12.run(fd);
    w16.run(fd);
    w20.run(fd);
    w32.run(fd);
    w40.run(fd);
    w64.run(fd);
    w70.run(fd);
    w192.run(fd);
    w205.run(fd);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
