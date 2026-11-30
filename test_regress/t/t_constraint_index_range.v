// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reading an element at an index out of range, which no guard keeps out, is an
// evaluation error: randomize() returns 0, also where the constraint is
// soft (IEEE 1800-2023 18.5.12, 18.5.8.1). A guard keeps the reads it guards out, but its own
// condition is read whatever its value.

// verilator lint_off SELRANGE
class Fixed;
  rand bit [3:0] v;
  rand bit [3:0] a[3];
  constraint c {a[5] == v;}
endclass
// verilator lint_on SELRANGE

class Dyn;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {d[5] == v;}
endclass

class Queue;
  rand bit [3:0] v;
  rand bit [3:0] q[$];
  constraint cs {q.size() == 3;}
  constraint c {q[5] == v;}
endclass

class StateQueue;
  rand bit [3:0] v;
  bit [3:0] sq[$] = '{7, 8, 9};
  constraint c {sq[5] == v;}
endclass

class StateIndex;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  int k = 5;
  constraint cs {d.size() == 3;}
  constraint c {d[k] == v;}
endclass

class Soft;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {soft d[5] == v;}
endclass

// verilator lint_off SELRANGE
class Packed;
  rand bit [3:0] v;
  rand bit [7:0] p;
  constraint c {p[9] == v[0];}
endclass
// verilator lint_on SELRANGE

class Neighbor;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {foreach (d[i]) d[i] < d[i+1];}
endclass

// Kept out by guards
class Guarded;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  int k = 5;
  constraint cs {d.size() == 3;}
  constraint c {
    if (k < d.size()) d[k] == v;
    (k < 3) -> d[k] == v;
    v == 5;
  }
endclass

class NeighborGuarded;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {foreach (d[i]) if (i < d.size() - 1) d[i] < d[i+1];}
endclass

// Read by a guard condition, which is read whatever its value
class GuardState;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {if (st[k] == 0) v == 7;}
endclass

class GuardElse;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {
    if (st[k] != 0) v == 7;
    else v == 9;
  }
endclass

class GuardCond;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {v == ((st[k] == 0) ? 4'd7 : 4'd9);}
endclass

class GuardKey;
  rand bit [3:0] v;
  bit [3:0] sa[int];
  constraint c {(sa[7] == 0) -> v == 7;}
  function new();
    sa[0] = 1;
  endfunction
endclass

class GuardRand;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {if (d[5] == 0) v == 7;}
endclass

class GuardInRange;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{0, 2, 3};
  int k = 0;
  constraint c {
    if (st[k] == 0) v == 7;
    else v == 9;
  }
endclass

// Read where a short-circuit operand reaches it
class GuardAnd;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  int lim;
  constraint c {
    if (k < lim && st[k] == 0) v == 7;
    else v == 9;
  }
endclass

class GuardOr;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  int lim;
  constraint c {
    if (k > lim || st[k] == 0) v == 7;
    else v == 9;
  }
endclass

class GuardSelect;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  int lim;
  constraint c {
    if (((k < lim) ? st[k] : 4'd1) == 0) v == 7;
    else v == 9;
  }
endclass

// Read where a random guard holds, which a solution may keep false
class GuardRandom;
  rand bit [3:0] v;
  rand bit g;
  rand bit [3:0] d[];
  bit force_g;
  constraint cs {d.size() == 3;}
  constraint c {
    if (force_g) g == 1;
    if (g && d[5] == 0) v == 7;
  }
endclass

// Read of a state array where a random guard holds
class GuardRandomState;
  rand bit [3:0] v;
  rand bit g;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {
    if (g) v == st[k];
    else v == 9;
  }
endclass

// Read in an operand of a ?: where its random condition selects it
class SelectRandom;
  rand bit [3:0] v;
  rand bit g;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  bit force_g;
  constraint c {
    if (force_g) g == 1;
    v == (g ? st[k] : 4'd0);
  }
endclass

// Read only through a constant select out of range, so not randomized on a failure
class ConstOnly;
  rand bit [3:0] v;
  rand bit [7:0] p;
  constraint c {
    // verilator lint_off SELRANGE
    p[9] == v[0];
    // verilator lint_on SELRANGE
    v[0] == 1'b1;
  }
endclass

// In range of the size solved with it
class Grown;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  constraint cs {d.size() == 3;}
  constraint c {d[2] == v; v == 6;}
endclass

// An implication without random variables, as a constraint and in a value, read in range
class StateImplies;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 1;
  int lim = 0;
  constraint c {(st[k] == 2) -> lim == 0;}
  constraint c_value {v[0] == ((st[k] == 2) -> 1'b0);}
endclass

module t;
  int randomize_result;

  initial begin
    begin
      automatic Fixed fixed = new;
      randomize_result = fixed.randomize();
      `checkd(randomize_result, 0);
      `checkd(fixed.v, 0);
    end
    begin
      automatic Dyn dyn = new;
      randomize_result = dyn.randomize();
      `checkd(randomize_result, 0);
      `checkd(dyn.d.size(), 0);
    end
    begin
      automatic Queue queue = new;
      randomize_result = queue.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic StateQueue stateQueue = new;
      randomize_result = stateQueue.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic StateIndex stateIndex = new;
      randomize_result = stateIndex.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic Soft soft_ = new;
      randomize_result = soft_.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic Packed packed_ = new;
      randomize_result = packed_.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic Neighbor neighbor = new;
      randomize_result = neighbor.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardState guardState = new;
      randomize_result = guardState.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardElse guardElse = new;
      randomize_result = guardElse.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardCond guardCond = new;
      randomize_result = guardCond.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardKey guardKey = new;
      randomize_result = guardKey.randomize();
      `checkd(randomize_result, 0);
      `checkd(guardKey.sa.exists(7), 0);
    end
    begin
      automatic GuardRand guardRand = new;
      randomize_result = guardRand.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardAnd guardAnd = new;
      automatic GuardOr guardOr = new;
      automatic GuardSelect guardSelect = new;
      // Reached
      guardAnd.lim = 10;
      randomize_result = guardAnd.randomize();
      `checkd(randomize_result, 0);
      guardOr.lim = 10;
      randomize_result = guardOr.randomize();
      `checkd(randomize_result, 0);
      guardSelect.lim = 10;
      randomize_result = guardSelect.randomize();
      `checkd(randomize_result, 0);
      // Not reached
      guardAnd.lim = 3;
      randomize_result = guardAnd.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardAnd.v, 9);
      guardOr.lim = 3;
      randomize_result = guardOr.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardOr.v, 7);
      guardSelect.lim = 3;
      randomize_result = guardSelect.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardSelect.v, 9);
    end
    begin
      automatic GuardRandom guardRandom = new;
      repeat (5) begin
        randomize_result = guardRandom.randomize();
        `checkd(randomize_result, 1);
        `checkd(guardRandom.g, 0);
      end
      guardRandom.force_g = 1;
      randomize_result = guardRandom.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardRandomState guardRandomState = new;
      repeat (5) begin
        randomize_result = guardRandomState.randomize();
        `checkd(randomize_result, 1);
        `checkd(guardRandomState.g, 0);
        `checkd(guardRandomState.v, 9);
      end
    end
    begin
      automatic SelectRandom selectRandom = new;
      repeat (5) begin
        randomize_result = selectRandom.randomize();
        `checkd(randomize_result, 1);
        `checkd(selectRandom.g, 0);
      end
      selectRandom.force_g = 1;
      randomize_result = selectRandom.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic ConstOnly constOnly = new;
      constOnly.p = 11;
      repeat (2) begin
        randomize_result = constOnly.randomize();
        `checkd(randomize_result, 0);
        `checkd(constOnly.p, 11);
      end
    end
    begin
      automatic GuardInRange guardInRange = new;
      repeat (5) begin
        randomize_result = guardInRange.randomize();
        `checkd(randomize_result, 1);
        `checkd(guardInRange.v, 7);
      end
    end
    begin
      automatic Guarded guarded = new;
      repeat (5) begin
        randomize_result = guarded.randomize();
        `checkd(randomize_result, 1);
        `checkd(guarded.v, 5);
        `checkd(guarded.d.size(), 3);
      end
    end
    begin
      automatic NeighborGuarded neighborGuarded = new;
      repeat (5) begin
        randomize_result = neighborGuarded.randomize();
        `checkd(randomize_result, 1);
        `checkd(neighborGuarded.d.size(), 3);
        `checkd(neighborGuarded.d[0] < neighborGuarded.d[1], 1);
        `checkd(neighborGuarded.d[1] < neighborGuarded.d[2], 1);
      end
    end
    begin
      automatic Grown grown = new;
      repeat (5) begin
        grown.d.delete();
        randomize_result = grown.randomize();
        `checkd(randomize_result, 1);
        `checkd(grown.d.size(), 3);
        `checkd(grown.d[2], 6);
      end
    end

    begin
      automatic StateImplies stateImplies = new;
      randomize_result = stateImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateImplies.v[0], 0);
      stateImplies.k = 0;
      randomize_result = stateImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateImplies.v[0], 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
