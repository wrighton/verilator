// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Variables BLKANDNBLK is still reported for, also when a blocking write in clocked logic overlaps
// a nonblocking update: built with the warning waived, by option or by a configuration file
// matching the statements it names, each case keeps the results it had before.

// ---- rp
// A blocking write in the action of a final deferred assertion, run by a process combinational
// as other logic is, and an always procedure writing the same variable, which so is not kept
// from being combinational: BLKANDNBLK is reported as before, and waiving it keeps the results
// it had before
module rp;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic b = 0;
  logic chk = 1;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(b) x = {8{b}};
  always @(posedge clk) x <= d;
  function void setx();
    x = 8'h77;
  endfunction
  always_comb
    assert final (chk)
    else setx();
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(x, 8'hff);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 d = 8'h33;
    b = 0;
    clk = 1;
    #1 `checkh(x, 8'h33);
    #9 clk = 0;
    #10 b = 1;
    b = 0;  // A zero-time change of b, which runs the combinational process
    #1 `checkh(x, 8'h00);
    done = 1;
  end
endmodule

// ---- rp_real
// As rp, for a variable not of a packed type
module rp_real;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic b = 0;
  logic chk = 1;
  real r;
  always @(b) r = b ? 1.0 : 0.0;
  always @(posedge clk) r <= 2.5;
  function void setr();
    r = 7.0;
  endfunction
  always_comb
    assert final (chk)
    else setr();
  initial begin
    #10 b = 1;
    #1 if (r != 1.0) $stop;
    #9 clk = 1;
    #1 if (r != 1.0) $stop;  // The combinational process ran again after the update
    done = 1;
  end
endmodule

// ---- ff
// A variable an always_ff updates by a nonblocking assignment, also written by an always
// procedure and by a blocking assignment in clocked logic: BLKANDNBLK is reported as before, and
// waiving it keeps the results it had before
module ff;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(a) x = a;
  always @(posedge clk2) x = c;
  always_ff @(posedge clk) x <= d;
  initial begin
    #1 a = 1;
    #1 `checkh(x, 8'h01);
    c = 8'h22;
    clk2 = 1;
    #1 `checkh(x, 8'h22);
    clk2 = 0;
    #1 d = 8'h33;
    clk = 1;
    #1 `checkh(x, 8'h33);
    clk = 0;
    #1 a = 4;
    c = 8'h55;
    d = 8'h66;
    clk = 1;
    clk2 = 1;
    #1 `checkh(x, 8'h66);
    clk = 0;
    clk2 = 0;
    #1 a = 8'h07;
    #1 `checkh(x, 8'h07);
    done = 1;
  end
endmodule

// ---- noevent
// As ff, the nonblocking assignment in an always procedure with no event control
module noevent;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  always @(a) x = a;
  always @(posedge clk2) x = c;
  always begin
    @(posedge clk);
    x <= d;
  end
  initial begin
    #1 a = 1;
    #1 `checkh(x, 8'h01);
    c = 8'h22;
    clk2 = 1;
    #1 `checkh(x, 8'h22);
    clk2 = 0;
    #1 d = 8'h33;
    clk = 1;
    #1 `checkh(x, 8'h33);
    clk = 0;
    #1 a = 8'h07;
    #1 `checkh(x, 8'h07);
    done = 1;
  end
endmodule

module t;
  rp u_rp ();
  rp_real u_rp_real ();
  ff u_ff ();
  noevent u_noevent ();

  initial begin
    wait (u_rp.done && u_rp_real.done && u_ff.done && u_noevent.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
