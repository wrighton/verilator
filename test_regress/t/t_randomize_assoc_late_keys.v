// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Elements of an associative array whose keys are added after new(), or after a solve, are
// constrained by constraints naming their keys as by a foreach over the array

class StrKeys;
  rand bit [7:0] m[string];
  constraint c {
    m["0"] == 8'd2;
    m["A"] == 8'd12;
    m["abcdefghijklmnop"] == 8'd4;
  }
endclass

class IntKeys;
  rand bit [7:0] m[int];
  constraint c {
    m[5] == 8'd12;
    m[-3] == m[5] + 1;
  }
endclass

class ForeachKeys;
  rand bit [7:0] m[string];
  constraint c {foreach (m[k]) m[k] == 8'(k.len() + 3);}
endclass

class ForeachIntKeys;
  rand bit [7:0] m[int];
  constraint c {foreach (m[k]) m[k] == 8'd30;}
endclass

class NestedKeys;
  rand bit [7:0] m[int][string];
  constraint c {m[3]["x"] == 8'd21;}
endclass

class Related;
  rand bit [7:0] m[string];
  constraint c {
    m["lo"] < m["hi"];
    m["hi"] == 8'd10;
    m["lo"] > 8'd8;
  }
endclass

class Unsat;
  rand bit [7:0] m[string];
  constraint c {
    m["a"] == 8'd1;
    m["a"] == 8'd2;
  }
endclass

module t;
  initial begin
    automatic StrKeys sk = new;
    automatic IntKeys ik = new;
    automatic ForeachKeys fk = new;
    automatic ForeachIntKeys fik = new;
    automatic NestedKeys nk = new;
    automatic Related rk = new;
    automatic Unsat uk = new;
    int randomize_result;

    // Keys added after new()
    sk.m["0"] = 0;
    sk.m["A"] = 0;
    sk.m["abcdefghijklmnop"] = 0;
    randomize_result = sk.randomize();
    `checkd(randomize_result, 1)
    `checkd(sk.m["0"], 2)
    `checkd(sk.m["A"], 12)
    `checkd(sk.m["abcdefghijklmnop"], 4)

    ik.m[5] = 0;
    ik.m[-3] = 0;
    randomize_result = ik.randomize();
    `checkd(randomize_result, 1)
    `checkd(ik.m[5], 12)
    `checkd(ik.m[-3], 13)

    // Including the empty key
    fk.m[""] = 0;
    fk.m["ab"] = 0;
    fk.m["abcd"] = 0;
    randomize_result = fk.randomize();
    `checkd(randomize_result, 1)
    `checkd(fk.m[""], 3)
    `checkd(fk.m["ab"], 5)
    `checkd(fk.m["abcd"], 7)
    // A key removed, and one added, after a solve: the others solved, the removed key not
    // added again
    fk.m.delete("ab");
    fk.m["xyz123"] = 0;
    randomize_result = fk.randomize();
    `checkd(randomize_result, 1)
    `checkd(fk.m.size(), 3)
    `checkd(fk.m.exists("ab"), 0)
    `checkd(fk.m["abcd"], 7)
    `checkd(fk.m["xyz123"], 9)

    // Keys added only after a first solve, of an empty array
    randomize_result = fik.randomize();
    `checkd(randomize_result, 1)
    fik.m[4] = 0;
    fik.m[-2] = 0;
    randomize_result = fik.randomize();
    `checkd(randomize_result, 1)
    `checkd(fik.m[4], 30)
    `checkd(fik.m[-2], 30)

    nk.m[3]["x"] = 0;
    randomize_result = nk.randomize();
    `checkd(randomize_result, 1)
    `checkd(nk.m[3]["x"], 21)

    rk.m["lo"] = 0;
    rk.m["hi"] = 0;
    randomize_result = rk.randomize();
    `checkd(randomize_result, 1)
    `checkd(rk.m["lo"], 9)
    `checkd(rk.m["hi"], 10)

    // Contradictory constraints on a key added after new(): not solved, values kept
    uk.m["a"] = 8'd5;
    randomize_result = uk.randomize();
    `checkd(randomize_result, 0)
    `checkd(uk.m["a"], 5)

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
