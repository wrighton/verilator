// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Model and diversity assumption replies
class Packet;
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint c {
    a > 8'd10;
    b < 8'd200;
    a != b;
  }
endclass

// Soft constraint relaxation replies
class Softy;
  rand bit [7:0] s;
  constraint sc {
    soft s == 8'd42;
    s > 8'd100;
  }
endclass

// Compatible soft constraints before and after a prioritized relaxation chunk.
class SoftUnknown;
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [6:0] z;
  constraint c_domain {
    x < 7'd3;
    y < 7'd3;
    z < 7'd3;
  }
  constraint c_kept_domain {y == 7'd0;}
  constraint c_low {soft y == 7'd1;}
  constraint c_soft {soft x == 7'd1;}
  constraint c_high {soft z == 7'd1;}
  constraint c_order {solve x before y;}
endclass

// Phased solve...before replies. Random trial values almost never fit x, so its phase is
// solved afresh and its value comes back in a phase value reply. x is a whole number of hex
// digits wide, so a reply can write it in #h notation.
class Phased;
  rand bit [27:0] x;
  rand bit [3:0] y;
  constraint order_c {solve x before y;}
  constraint rel_c {
    x < 28'd15;
    y > x[3:0];
  }
endclass

// Phased replies for an array layer, whose elements arrive as (select ...) terms, and an
// array with no element, which arrives as a whole array value
class PhasedArr;
  rand bit [4:0] w[2];
  rand bit [4:0] e[];  // No size constraint, so pinned whole: the phase_whole_* modes
  rand bit [3:0] k;
  constraint order_c {
    solve w before k;
    solve e before k;
  }
  constraint rel_c {
    foreach (w[i]) w[i] inside {[5'd1 : 5'd20]};
    foreach (e[i]) e[i] != {1'b0, k};
    k != w[0][3:0];
  }
endclass

// Array element replies, which arrive as (select ...) terms; a key wider than 32 bits
// names its element in hex, and an array with no element is still a solver variable
class Arr;
  rand bit [7:0] q[3];
  rand bit [7:0] wide[bit [64:0]];
  rand bit [7:0] z;
  rand bit [7:0] e[];
  constraint ac {
    foreach (q[i]) q[i] > 8'd20;
    foreach (wide[k]) wide[k] == 8'd77;
    z != 8'd200;
    foreach (e[i]) e[i] < 8'd50;
  }
  function new;
    wide[65'h1_2345_6789_abcd_ef01] = 0;
  endfunction
endclass

// Unsatisfiable, so the unsat core is queried
class Unsat;
  rand bit [7:0] u;
  constraint uc {
    u > 8'd200;
    u < 8'd100;
  }
endclass

// Diversity pin round replies: the soft constraint keeps this off the UniGen2 sampler,
// and any random target bit differing from the fixed value is a conflicting assumption
class Pinned;
  rand bit [6:0] v;
  constraint pc {
    v == 7'h55;
    soft v[0] == 1'b1;
  }
endclass

// A variable whose rand_mode is off is still answered, but not written
class Frozen;
  rand bit [7:0] f;
  rand bit [7:0] g;
  constraint fc {
    f != g;
    soft f > 8'd10;
  }
endclass

// Elements that can take one value only: the pin of each element drawn 1 conflicts, and
// once a few of them did, the others of the array are checked one by one
class Bits;
  rand bit a[64];
  constraint bc {foreach (a[i]) a[i] == 1'b0;}
endclass

// A wide value that is one of two constants: once both its halves conflict, the one
// dropped is a guess, checked again alone
class Either;
  rand bit [199:0] z;
  constraint zc {z inside {200'h5, 200'h7};}
endclass

// A wide value picked among constants, with a soft constraint (no UniGen2): whether it
// can change at all is checked over its parts together
class Consts;
  rand bit [255:0] d;
  rand bit s;
  constraint dc {
    d inside {256'hd76d4330f1446beab0c11fdecb91ce375bc8fbbcbde5c0994164d8399f767c45,
              256'hc6a5387777330bdbd7210dff076ce2ef87b0b125ec1d7da0a6eb8c9ebd69fe29};
    soft s;
  }
endclass

// A dist of an expression, drawn by its weights after the solution is found
// Weighted elements whose sum is drawn first (see prePinSums), and two dists drawn after it
class PreBatch;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [7:0] d[8];
  constraint c {
    (a ^ 8'h55) dist {1 := 1, 2 := 1};
    (b ^ 8'haa) dist {1 := 1, 2 := 1};
    foreach (d[i]) d[i] dist {[0 : 9] :/ 1, [10 : 19] :/ 1};
    d.sum() with (32'(item)) == 32'd100;
  }
endclass

class DistDrawn;
  rand bit [6:0] a;
  rand bit [6:0] b;
  constraint c {
    (a ^ 7'h55) dist {0 := 1, 127 := 1};
    b == (a ^ 7'h03);
  }
endclass

// Two dists of one line, each drawing its low bucket for half of the calls, and a soft
// constraint that holds
class Weighted;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [7:0] c;
  constraint d {
    (a ^ 8'h55) dist {[0 : 9] :/ 1, [10 : 200] :/ 1}; (b ^ 8'haa) dist {[0 : 9] :/ 1, [10 : 200] :/ 1};
  }
  constraint s {soft c == 8'h5d;}
endclass

// A layer wide enough for its parity to be drawn with a check of its own
class WidePhase;
  rand bit [7:0] d[12];
  rand bit [7:0] k;
  constraint ph {solve d before k;}
  constraint h {
    foreach (d[i]) d[i] < 100;
    k == d[0] + d[11];
  }
  constraint s {soft k < 80;}
endclass

// A space large enough that every call must give a new value
class Wide;
  rand bit [14:0] w;
  rand bit [16:0] v;
  constraint wc {w != v[14:0];}
endclass

// Spread after a relaxation of its soft
class Spread;
  rand bit [15:0] a;
  rand bit [15:0] b;
  constraint c {a != b;}
  constraint s {soft a[0];}
endclass

// A dist drawn, and a member the spreading spreads after it
class DistKept;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [7:0] c;
  constraint k {
    (a ^ 7'h55) dist {0 := 1, 127 := 1};
    b == (a ^ 7'h03);
    c < 8'd200;
  }
endclass

// Two dists, drawn together first, then one by one
class RetainedPick;
  rand bit [6:0] a;
  rand bit [6:0] b;
  constraint c {
    (a ^ 7'h55) dist {0 := 1, 127 := 1};
    (b ^ 7'h2a) dist {0 := 1, 127 := 1};
    a != b;
  }
endclass

module t;
  // t_randomize_solver_reply runs the +MODE=weighted rows alone
  task automatic weighted_rounds;
    automatic Weighted wt = new;
    automatic int npass = 0;
    automatic int low_a = 0;
    automatic int low_b = 0;
    wt.srandom(5);
    repeat (200) begin
      automatic int rc = wt.randomize();
      if (rc != 0) npass++;
      `checkd(wt.c, 8'h5d);
      if ((wt.a ^ 8'h55) < 10) low_a++;
      if ((wt.b ^ 8'haa) < 10) low_b++;
    end
    // The draws the solver makes in time are weighted
    if (!$test$plusargs("CUT_A")) `check_range(low_a, 70, 130);
    if (!$test$plusargs("CUT_B")) `check_range(low_b, 70, 130);
    $write("NPASS=%0d\n", npass);
  endtask

  // t_randomize_solver_reply runs the +MODE=widephase rows alone
  task automatic widephase_rounds;
    automatic WidePhase wp = new;
    automatic int npass = 0;
    repeat (3) begin
      automatic int rc = wp.randomize();
      if (rc != 0) npass++;
      `checkd(wp.k, 8'(wp.d[0] + wp.d[11]));
    end
    $write("NPASS=%0d\n", npass);
  endtask

  // t_randomize_solver_reply runs the +MODE=spread rows alone
  task automatic spread_rounds;
    automatic Spread sp = new;
    automatic int npass = 0;
    repeat (3) begin
      automatic int rc = sp.randomize();
      if (rc != 0) npass++;
      `checkd(sp.a != sp.b, 1'b1);
    end
    $write("NPASS=%0d\n", npass);
  endtask

  task automatic soft_unknown;
    automatic SoftUnknown value = new;
    automatic int phased = 0;
    automatic int expected = 1;
    automatic int kept = 0;
    automatic int ok;
    if ($value$plusargs("PHASED=%d", phased)) begin
    end
    if ($value$plusargs("EXPECT=%d", expected)) begin
    end
    if ($value$plusargs("KEPT=%d", kept)) begin
    end
    if (phased == 0) value.c_order.constraint_mode(0);
    value.c_kept_domain.constraint_mode(kept != 0);
    value.c_low.constraint_mode(kept != 0);
    value.c_high.constraint_mode(kept != 0);
    value.x = 7'd7;
    value.y = 7'd6;
    value.z = 7'd5;
    ok = value.randomize();
    `checkd(ok, expected);
    if (ok != 0) begin
      `checkd(value.x, 7'd1);
      `checkd(value.y < 7'd3, 1'b1);
      if (kept != 0) begin
        `checkd(value.y, 7'd0);
        `checkd(value.z, 7'd1);
      end
      else begin
        `checkd(value.z < 7'd3, 1'b1);
      end
    end
    else begin
      `checkd(value.x, 7'd7);
      `checkd(value.y, 7'd6);
      `checkd(value.z, 7'd5);
    end
  endtask

  // t_randomize_solver_reply runs each +MODE=cut_* row alone, so TAMPER_AT counts the
  // replies of its one call
  task automatic cut_round;
    automatic Bits bt = new;
    automatic Either ei = new;
    automatic Consts cs = new;
    automatic int rc;
    if ($test$plusargs("MODE=cut_bits")) begin
      bt.srandom(63);
      rc = bt.randomize();
      foreach (bt.a[i]) `checkd(bt.a[i], 1'b0);
    end else if ($test$plusargs("MODE=cut_either")) begin
      ei.srandom(1);
      rc = ei.randomize();
      `checkd(ei.z inside {200'h5, 200'h7}, 1'b1);
    end else begin
      cs.srandom(1);
      rc = cs.randomize();
      `checkd(cs.d inside {256'hd76d4330f1446beab0c11fdecb91ce375bc8fbbcbde5c0994164d8399f767c45,
                           256'hc6a5387777330bdbd7210dff076ce2ef87b0b125ec1d7da0a6eb8c9ebd69fe29},
              1'b1);
    end
    `checkd(rc, 1);
    $write("NPASS=%0d\n", rc);
  endtask

  // t_randomize_solver_reply runs the +MODE=pins rows alone, so the replies their
  // TAMPER_AT counts start at the first Pinned call
  task automatic pin_rounds;
    automatic Pinned pn = new;
    automatic int npass = 0;
    automatic int rc;
    pn.srandom(13);
    for (int i = 0; i < 4; ++i) begin
      rc = pn.randomize();
      if (rc != 0) npass++;
      // A pin round that gives up keeps the base solution
      `checkd(pn.v, 7'h55);
    end
    $write("NPASS=%0d\n", npass);
  endtask

  // t_randomize_solver_reply runs the +MODE=frozen rows alone, so TAMPER_AT counts the
  // replies of these calls
  task automatic frozen_rounds;
    automatic Frozen fr = new;
    automatic int npass = 0;
    automatic int rc;
    fr.g = 8'd9;
    fr.g.rand_mode(0);
    for (int i = 0; i < 4; ++i) begin
      fr.f = 8'd5;
      rc = fr.randomize();
      // A randomize that failed must leave the variables alone
      if (rc != 0) npass++;
      else `checkd(fr.f, 8'd5);
      `checkd(fr.g, 8'd9);
    end
    $write("NPASS=%0d\n", npass);
  endtask

  // t_randomize_solver_reply runs the +MODE=distkept rows alone
  task automatic dist_kept;
    automatic DistKept dk = new;
    automatic int rc = dk.randomize();
    `checkd(rc, 1);
    `checkd(dk.b, dk.a ^ 7'h03);
    `checkd(dk.c < 8'd200, 1'b1);
    $write("NPASS=%0d A=%0h\n", rc, dk.a);
  endtask

  // t_randomize_solver_reply runs the +MODE=retained rows alone
  task automatic retained_pick;
    automatic RetainedPick rp = new;
    automatic int rc = rp.randomize();
    `checkd(rc, 1);
    `checkd(rp.a != rp.b, 1'b1);
    $write("NPASS=%0d A=%0h\n", rc, rp.a);
  endtask

  // t_randomize_solver_reply runs the +MODE=dist rows alone, so TAMPER_AT counts the replies
  // of this call: a draw cut short keeps the solution found before it
  task automatic dist_draw;
    automatic DistDrawn dd = new;
    automatic int rc = dd.randomize();
    `checkd(rc, 1);
    `checkd((dd.a ^ 7'h55) == 7'h00 || (dd.a ^ 7'h55) == 7'h7f, 1'b1);
    `checkd(dd.b, dd.a ^ 7'h03);
    $write("NPASS=%0d A=%0h\n", rc, dd.a);
  endtask

  // t_randomize_solver_reply runs the +MODE=phased rows alone, so TAMPER_AT counts the
  // phase value replies of these calls
  task automatic phased_rounds;
    automatic Phased ph = new;
    automatic PhasedArr pa = new;
    automatic int npass = 0;
    automatic int rc;
    ph.srandom(7);
    pa.srandom(7);
    for (int i = 0; i < 4; ++i) begin
      rc = ph.randomize();
      if (rc != 0) begin
        npass++;
        `checkd(ph.y > ph.x[3:0], 1'b1);
      end
      rc = pa.randomize();
      if (rc != 0) begin
        npass++;
        `checkd(pa.k != pa.w[0][3:0], 1'b1);
      end
    end
    $write("NPASS=%0d\n", npass);
  endtask

  // Every call gives a new value, also when the solver does not support assumption rounds
  task automatic wide_rounds;
    automatic Wide wd = new;
    automatic int rc;
    automatic bit [31:0] last;
    wd.srandom(29);
    for (int i = 0; i < 20; ++i) begin
      rc = wd.randomize();
      `checkd(rc, 1);
      `checkd(wd.w != wd.v[14:0], 1);
      if (i > 0) `checkd({wd.w, wd.v} != last, 1);
      last = {wd.w, wd.v};
    end
  endtask

  initial begin : checks
    automatic Packet p = new;
    automatic Softy s = new;
    automatic Phased ph = new;
    automatic Arr ar = new;
    automatic Unsat un = new;
    automatic int npass = 0;
    automatic int rc;
    if ($test$plusargs("MODE=soft_unknown")) begin
      soft_unknown();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=pins")) begin
      pin_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      // $finish ends the run only after this process stops, so leave before the checks
      disable checks;
    end
    if ($test$plusargs("MODE=cut_")) begin
      cut_round();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=weighted")) begin
      weighted_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=widephase")) begin
      widephase_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=spread")) begin
      spread_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=wide")) begin
      wide_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=phased")) begin
      phased_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=prebatch")) begin
      automatic PreBatch pb = new;
      automatic int rc = pb.randomize();
      `checkd(rc, 1);
      $write("D=%p\n", pb.d);
      // Later calls draw sums of their own, not asserting those of the calls before
      repeat (3) begin
        automatic int sum = 0;
        rc = pb.randomize();
        `checkd(rc, 1);
        foreach (pb.d[i]) sum += int'(pb.d[i]);
        `checkd(sum, 100);
      end
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=distkept")) begin
      dist_kept();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=retained")) begin
      retained_pick();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=dist")) begin
      dist_draw();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    if ($test$plusargs("MODE=frozen")) begin
      frozen_rounds();
      $write("*-* All Finished *-*\n");
      $finish;
      disable checks;
    end
    for (int i = 0; i < 4; ++i) begin
      // Below the constraint, so any model the runtime applies overwrites it
      p.a = 8'd5;
      rc = p.randomize();
      // A randomize that failed must leave the variable alone, one that passed must solve
      if (rc != 0) begin
        npass++;
        `checkd(p.a > 8'd10, 1'b1);
      end
      else `checkd(p.a, 8'd5);
      rc = s.randomize();
      if (rc != 0) npass++;
      rc = ph.randomize();
      if (rc != 0) npass++;
      ar.q[0] = 8'd7;
      rc = ar.randomize();
      if (rc != 0) begin
        npass++;
        `checkd(ar.wide[65'h1_2345_6789_abcd_ef01], 8'd77);
      end
      else `checkd(ar.q[0], 8'd7);
      `checkd(ar.e.size(), 0);
      rc = un.randomize();
      `checkd(rc, 0);  // zero-ok: constraints are unsatisfiable
    end
    $write("NPASS=%0d\n", npass);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
