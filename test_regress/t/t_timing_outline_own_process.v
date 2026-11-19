// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Outlined parts of coroutines that instantiate their own process for their calls, such as
// std::semaphore::get and a public task called from C++: the parts that use it get that process
module t;
  int a, b, c;
  int d  /*verilator public_flat_rd*/;
  int e  /*verilator public_flat_rd*/;
  int f  /*verilator public_flat_rd*/;
  int g, h;
  /* verilator lint_off UNOPTPUBLIC */
  task automatic pub(input int n);
    // verilator public
    process p;
    p = process::self();
    #1;
    if (n > 0) begin
      if (n > 1) d = d + 1;
      if (n > 2) d = d + 2;
      if (n > 3) d = d + 4;
      if (n > 4) d = d + 8;
      if (n > 5) d = d + 16;
      if (n > 6) d = d + 32;
      if (n > 7) d = d + 64;
      if (n > 8) d = d + 128;
      if (n > 9) d = d + 256;
      if (n > 10) d = d + 512;
      if (n > 11) d = d + 1024;
      if (n > 12) d = d + 2048;
      if (p == process::self()) d = d + 4096;
      fork
        #1 e = e + 1;
      join_none
      wait fork;
      if (e == 1) e = e + 2;
      fork
        #1 f = 1;
      join_none
      if (n > 1) begin
        if (n > 1) g = g + 2;
        if (n > 2) g = g + 3;
        if (n > 3) g = g + 4;
        if (n > 4) g = g + 5;
        if (n > 5) g = g + 6;
        if (n > 6) g = g + 7;
        if (n > 7) g = g + 8;
        if (n > 8) g = g + 9;
        if (n > 9) g = g + 10;
        if (n > 10) g = g + 11;
        if (n > 11) g = g + 12;
        if (n > 12) g = g + 13;
        if (n > 0) g = g + 14;
        if (n > 1) g = g + 15;
        if (n > 2) g = g + 16;
        if (n > 3) g = g + 17;
        if (n > 4) g = g + 18;
        if (n > 5) g = g + 19;
        if (n > 6) g = g + 20;
        if (n > 7) g = g + 21;
        if (n > 8) g = g + 22;
        if (n > 9) g = g + 23;
        if (n > 10) g = g + 24;
        if (n > 11) g = g + 25;
        if (n > 12) g = g + 26;
        if (n > 0) g = g + 27;
        if (n > 1) g = g + 28;
        if (n > 2) g = g + 29;
        if (n > 3) g = g + 30;
        if (n > 4) g = g + 31;
        disable fork;
      end
    end
  endtask
  /* verilator lint_on UNOPTPUBLIC */
  // A coroutine with no process, outlined, still has none, nor have its parts
  initial begin
`ifdef VERILATOR
    h = $c32("0");
`endif
    #1;
    if (h == 0) begin
      if (h > 1) h = h + 2;
      if (h > 2) h = h + 3;
      if (h > 3) h = h + 4;
      if (h > 4) h = h + 5;
      if (h > 5) h = h + 6;
      if (h > 6) h = h + 7;
      if (h > 7) h = h + 8;
      if (h > 8) h = h + 9;
      if (h > 9) h = h + 10;
      if (h > 10) h = h + 11;
      if (h > 11) h = h + 12;
      if (h > 12) h = h + 13;
      if (h > 0) h = h + 14;
      if (h > 1) h = h + 15;
      if (h > 2) h = h + 16;
      #1;
      if (h > 3) h = h + 17;
      if (h > 4) h = h + 18;
      if (h > 5) h = h + 19;
      if (h > 6) h = h + 20;
      if (h > 7) h = h + 21;
      if (h > 8) h = h + 22;
      if (h > 9) h = h + 23;
      if (h > 10) h = h + 24;
      if (h > 11) h = h + 25;
      if (h > 12) h = h + 26;
      if (h > 0) h = h + 27;
      if (h > 1) h = h + 28;
      if (h > 2) h = h + 29;
      if (h > 3) h = h + 30;
      if (h > 4) h = h + 31;
      if (h != 0) $finish;
    end
  end
  initial begin
    begin : blk
      #1;
      fork
        begin
          #1 a = a + 1;
        end
        begin
          b = b + 1;
        end
      join
      if (a[0]) disable blk;
      c = 5;
    end
    `checkd(a, 1);
    `checkd(b, 1);
    `checkd(c, 0);
    #10;
    $finish;
  end
endmodule
