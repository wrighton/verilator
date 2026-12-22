// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%x exp='b%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define IMPURE_ONE |($random | $random)
// verilog_format: on

module t;
  reg [1:0] a = 0, b = 1;
  reg [1:0] r;

  logic [7:0] raw = 8'hA5;
  logic [7:0] fa  /* verilator forceable */;
  assign fa = raw;
  logic fb;
  logic fc  /* verilator forceable */;

  // The value of a non-static class property, procedurally assigned or forced
  class Cnt;
    int cnt = 3;
  endclass
  Cnt cobj = new;
  int ca;
  int cf;
  initial begin
    assign ca = cobj.cnt + 1;
    force cf = cobj.cnt;
    `checkb(ca, 4)
    cobj.cnt = 7;
    `checkb(ca, 8)
    #1;
    `checkb(cf, 7)
    deassign ca;
    release cf;
    cobj.cnt = 9;
    #1;
    `checkb(ca, 8)
    `checkb(cf, 7)
  end

  initial begin
    r = 2'b00;
    assign r = 2'b01;
    `checkb(r, 2'b01)
    r = 2'b00;  // ignored
    #1;
    `checkb(r, 2'b01)
    deassign r;
    `checkb(r, 2'b01)
    r = 2'b00;
    `checkb(r, 2'b00)
    assign r = a;
    `checkb(r, 2'b00)
    a = 2'b01;
    `checkb(r, 2'b01)
    a = 2'b00;
    `checkb(r, 2'b00)
    force r = a + b;
    a = 2'b00;
    b = 2'b00;
    #1;
    `checkb(r, 2'b00)
    a = 2'b01;
    b = 2'b01;
    #1;
    `checkb(r, 2'b10)
    assign r = b;  // covered
    r = 2'b11;  // ignored
    `checkb(r, 2'b10)
    release r;
    `checkb(r, 2'b01)
    b = 2'b00;
    `checkb(r, 2'b00)

    for (int i = 0; i < 20; ++i) begin
      raw = 8'h11 + i[7:0];
      `checkb(fa, raw)
    end
    raw = 8'hA5;

    if (`IMPURE_ONE == 0) force fa = 8'h00;
    else release fa;
    assign fb = 1'b1;
    `checkb(fa, 8'hA5);
    `checkb(fb, 1'b1);

    assign fc = 1'b1;
    #1 deassign fc;
    #1;
    fc <= 1'b0;
    #1;
    `checkb(fc, 1'b0);

    $finish;
  end

  // A procedural continuous assignment follows a source read nowhere else
  logic [7:0] pv;
  logic [7:0] px;
  initial begin
    pv = 8'h5a;
    assign px = pv;
    #0;
    `checkb(px, 8'h5a)
    pv = 8'h3c;
    #0;
    `checkb(px, 8'h3c)
    deassign px;
  end
endmodule
