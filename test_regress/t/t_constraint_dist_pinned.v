// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Dists of many elements that other constraints hold at 0, so that the picks of 1 conflict
// with them, and a soft that holds
class Pinned;
  rand bit p[200];
  rand bit q[200];
  rand bit [6:0] pct;
  constraint c_pin {
    foreach (p[i]) p[i] == 1'b0;
    foreach (q[i]) q[i] == 1'b0;
  }
  constraint c_dist {
    foreach (p[i]) p[i] dist {1'b0 :/ 4, 1'b1 :/ 1};
    foreach (q[i]) q[i] dist {1'b0 :/ 4, 1'b1 :/ 1};
  }
  constraint c_pct {pct <= 7'd100;}
  constraint c_soft {soft pct == 7'd50;}
endclass

// Softs that fit, as many as the first chunk tried after all of them; then softs that
// conflict with the constraints; then two of a free variable that exclude each other, of
// the lowest priority. The first chunk fits, those of the two its model leaves are set
// aside, one check each, then the softs that conflict are dropped at once; the later of
// the two is kept.
class Mixed;
  rand bit [3:0] w[64];
  rand bit p[62];
  rand bit [1:0] z;
  constraint c_z0 {soft z == 2'd0;}
  constraint c_z1 {soft z == 2'd1;}
  constraint c_pin {foreach (p[i]) p[i] == 1'b0;}
  constraint c_p {foreach (p[i]) soft p[i] == 1'b1;}
  constraint c_w {foreach (w[i]) soft w[i] == 4'(i);}
endclass

// As Mixed, the first chunk of 32 softs that fit is found by halving all 128 and then 64,
// the 64 conflicting; the softs that conflict, dropped at once, are all of that chunk's
// end, so the relaxation must not take the softs that end the 64 now for a conflicting
// rest: the last of them is q's, which holds
class Boundary;
  rand bit [3:0] w[32];
  rand bit p[24];
  rand bit f[31];
  rand bit [3:0] q;
  rand bit g[38];
  rand bit [1:0] z;
  constraint c_z0 {soft z == 2'd0;}
  constraint c_z1 {soft z == 2'd1;}
  constraint c_g {foreach (g[i]) soft g[i] == 1'b0;}
  constraint c_q {soft q == 4'd0;}
  constraint c_f {foreach (f[i]) soft f[i] == 1'b0;}
  constraint c_p {foreach (p[i]) soft p[i] == 1'b1;}
  constraint c_w {foreach (w[i]) soft w[i] == 4'(i);}
  constraint c_pin {
    foreach (p[i]) p[i] == 1'b0;
    foreach (f[i]) f[i] == 1'b0;
    foreach (g[i]) g[i] == 1'b0;
  }
endclass

// Softs that conflict only with each other, the later ones winning: many of those the model
// leaves can hold, so the softs are relaxed as before
class Free;
  rand bit [3:0] w[70];
  constraint c_low {foreach (w[i]) soft w[i] == 4'(i);}
  constraint c_high {foreach (w[i]) if (i % 2 == 0) soft w[i] == 4'(i + 1);}
endclass

module t;
  initial begin
    automatic Pinned c = new;
    automatic Mixed m = new;
    automatic Free f = new;
    automatic Boundary b = new;
    int randomize_result;
    int first_result;
    string which;
    // The result of the first call, which a solver replying out of step makes 0
    if (!$value$plusargs("first_result=%d", first_result)) first_result = 1;
    if (!$value$plusargs("class=%s", which)) which = "pinned";
    for (int k = 0; k < 3; ++k) begin
      if (which == "mixed") randomize_result = m.randomize();
      else if (which == "free") randomize_result = f.randomize();
      else if (which == "boundary") randomize_result = b.randomize();
      else randomize_result = c.randomize();
      `checkd(randomize_result, k == 0 ? first_result : 1);
      if (randomize_result == 0) continue;
      if (which == "mixed") begin
        foreach (m.w[i]) `checkd(m.w[i], 4'(i));
        foreach (m.p[i]) `checkd(m.p[i], 1'b0);
        `checkd(m.z, 2'd1);
      end else if (which == "boundary") begin
        foreach (b.w[i]) `checkd(b.w[i], 4'(i));
        foreach (b.p[i]) `checkd(b.p[i], 1'b0);
        `checkd(b.q, 4'd0);
        `checkd(b.z, 2'd1);
      end else if (which == "free") begin
        foreach (f.w[i]) `checkd(f.w[i], (i % 2 == 0) ? 4'(i + 1) : 4'(i));
      end else begin
        foreach (c.p[i]) begin
          `checkd(c.p[i], 1'b0);
          `checkd(c.q[i], 1'b0);
        end
        `checkd(c.pct, 7'd50);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
