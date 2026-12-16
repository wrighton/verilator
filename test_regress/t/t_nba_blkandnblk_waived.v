// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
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

// ---- sens_q
// A procedure sensitive to a queue, whose changes clocked logic cannot detect: it is not
// kept from being combinational, so the report and a waived build are as before
module sens_q;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int q[$];
  always @(q) x = 8'(q.size());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    q.push_back(1);
    q.push_back(2);
    q.push_back(3);
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 q.pop_back();
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- sens_d
// As sens_q, for a dynamic array
module sens_d;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int da[];
  always @(da) x = 8'(da.size());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    da = new[3];
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 da = new[2];
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- sens_a
// As sens_q, for an associative array
module sens_a;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  int aa[int];
  always @(aa) x = 8'(aa.num());
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    aa[1] = 1;
    aa[5] = 2;
    aa[9] = 3;
    #1 `checkh(x, 8'h03);
    #9 clk = 1;
    #1 `checkh(x, 8'h5a);
    #9 clk = 0;
    #10 aa.delete(5);
    #1 `checkh(x, 8'h02);
    done = 1;
  end
endmodule

// ---- flip_clk
// An array element written by a procedure, by an NBA on the edge that also updates by an NBA
// what the procedure is sensitive to, and at a run-time index by a blocking write in other
// clocked logic: as that may write any element, the procedure is not kept, the blocking write
// is not ordered before the commit, as combinational logic also writes the variable, and the
// report and a waived build are as before
module flip_clk;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic b = 0;
  logic nb = 1;
  int i = 2;
  logic [7:0] d = 0;
  logic [7:0] m[4];
  always @(b) m[2] = {8{b}};
  always @(posedge clk) m[2] <= d;
  always @(posedge clk) b <= nb;
  always @(posedge clk2) m[i] = 8'h77;
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    nb = 0;
    d = 8'h33;
    #10 clk = 1;
    #1 `checkh(m[2], 8'h00);
    #9 clk = 0;
    nb = 1;
    d = 8'h44;
    #10 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    #10 clk2 = 1;
    #1 `checkh(m[2], 8'hff);
    done = 1;
  end
endmodule

// ---- flip_ff
// As flip_clk, the run-time index write in an always_ff
module flip_ff;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic clk2 = 0;
  logic b = 0;
  logic nb = 1;
  int i = 2;
  logic [7:0] d = 0;
  logic [7:0] m[4];
  always @(b) m[2] = {8{b}};
  always @(posedge clk) m[2] <= d;
  always @(posedge clk) b <= nb;
  always_ff @(posedge clk2) m[i] = 8'h77;
  initial begin
    #10 d = 8'h5a;
    b = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    nb = 0;
    d = 8'h33;
    #10 clk = 1;
    #1 `checkh(m[2], 8'h00);
    #9 clk = 0;
    nb = 1;
    d = 8'h44;
    #10 clk = 1;
    #1 `checkh(m[2], 8'hff);
    #9 clk = 0;
    #10 clk2 = 1;
    #1 `checkh(m[2], 8'hff);
    done = 1;
  end
endmodule

module t;
  rp u_rp ();
  rp_real u_rp_real ();
  ff u_ff ();
  noevent u_noevent ();
  sens_q u_sens_q ();
  sens_d u_sens_d ();
  sens_a u_sens_a ();
  flip_clk u_flip_clk ();
  flip_ff u_flip_ff ();

  initial begin
    wait (u_rp.done && u_rp_real.done && u_ff.done && u_noevent.done
          && u_sens_q.done && u_sens_d.done && u_sens_a.done && u_flip_clk.done && u_flip_ff.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
