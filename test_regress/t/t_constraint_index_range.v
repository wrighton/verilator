// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint reads an element at an index out of range, or at a key that does not exist, as
// the value of Table 7-1, or the default the user gives an associative array (IEEE 1800-2023
// 7.4.5, 7.8.6, 7.9.11). Read by the condition of a guard, such an element is an evaluation
// error, which fails randomize(), unless operands of the condition without random variables
// decide it (IEEE 1800-2023 18.5.12). A guard keeps the reads it guards out.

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

// A dist reads each of its items, whichever the value is
class DistItem;
  rand bit [3:0] v;
  bit [3:0] d[] = '{1, 2, 3};
  int k = 5;
  constraint c {v dist {d[k] := 1, 4'd7 := 1};}
endclass

class DistItemRand;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  int k = 5;
  constraint cs {d.size() == 3;}
  constraint c {v dist {d[k] :/ 1, [8 : 15] :/ 1};}
endclass

class DistItemWeight;
  rand bit [3:0] v;
  bit [3:0] d[] = '{1, 2, 3};
  int k = 5;
  int w = 1;
  constraint c {v dist {d[k] := w, 4'd7 := 1};}
endclass

class DistItemInRange;
  rand bit [3:0] v;
  bit [3:0] d[] = '{1, 2, 3};
  int k = 1;
  constraint c {v dist {d[k] := 1, 4'd7 := 1};}
endclass

// Read by a guard condition with random variables, which do not keep the read out
class GuardRandomOperand;
  rand bit g;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {if (g && st[k] == 0) v == 7;}
endclass

// Read by a guard condition through the element read, and at an index counting back
class GuardOuter;
  rand bit [3:0] v;
  bit [3:0] st[3][2];
  int k = 5;
  constraint c {if (st[k][1] == 0) v == 7;}
endclass

class GuardBack;
  rand bit [3:0] v;
  bit [3:0] sq[$] = '{1, 2, 3};
  int k = 5;
  constraint c {if (sq[$-k] == 0) v == 7;}
endclass

typedef struct {bit [3:0] f;} member_t;
class GuardMember;
  rand bit [3:0] v;
  member_t sm[3];
  int k = 7;
  constraint c {if (sm[k].f == 0) v == 7;}
endclass

// An implication in a value is no guard: its antecedent reads as values do
class ValueImplies;
  rand bit g;
  rand bit w;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {g == 1; w == 0; v[0] == ((g && st[k] == 0) -> w);}
  constraint c_state {v[1] == ((st[k] == 1) -> 1'b0);}
endclass

// A soft constraint is an expression, whose implication is an operator, not a guard
class SoftImplies;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {soft (st[k] == 0) -> v == 7;}
endclass

// An if holding a soft constraint is a guard
class SoftGuard;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {if (st[k] == 0) soft v == 7;}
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

// A constraint implication without random variables, and one as the consequent of another
class StateGuardImplies;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  int lim = 0;
  constraint c {(st[k] == 0) -> lim == 0;}
endclass

class NestedImplies;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  int a = 1;
  constraint c {(a == 1) -> (st[k] == 0) -> v == 7;}
endclass

// Read by a guard condition through an element of a fixed-size array of queues
class GuardFixedQueue;
  rand bit [3:0] v;
  bit [3:0] sqf[3][$];
  int k = 5;
  int j = 1;
  constraint c {
    if (sqf[k][j] == 2) v == 7;
    else v == 9;
  }
  function new();
    foreach (sqf[i]) sqf[i] = '{1, 2};
  endfunction
endclass

// Read by the condition of a ?: in a value, or by an if-else with random variables
class ValueCondSelect;
  rand bit [3:0] v, w, x;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {w == 4; x == 6; v == ((st[k] == 0) ? w : x);}
endclass

class GuardRandomElse;
  rand bit g;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  constraint c {
    if (g && st[k] == 0) v == 7;
    else v == 9;
  }
endclass

// A packed part-select reads its bits in range, and zero out of range, also in a guard (IEEE
// 1800-2023 11.5.1)
// verilator lint_off SELRANGE
class PackedSelect;
  rand bit [7:0] p;
  rand bit [3:0] v, w, x, y;
  bit [7:0] sp = 8'hc5;
  int k = 5;
  constraint c {
    p == 8'hc5;
    v == p[9:6];
    if (p[9:6] == 3) w == 7;
    else w == 9;
    if (sp[9:6] == 3) x == 7;
    else x == 9;
    if (p[k+4] == 0) y == 7;
    else y == 9;
  }
endclass
// verilator lint_on SELRANGE

// Read by a guard condition through an element an index the solver picks selects, read as
// zero where invalid, as a guard on random variables
class GuardRandomReceiver;
  rand bit [3:0] v;
  rand bit ri;
  bit [3:0] qa[2][$];
  bit [3:0] aa[2][int];
  int j = 1;
  constraint c {
    ri == 1;
    if (qa[ri][j] == 5) v == 7;
    else v == 9;
  }
  constraint c_key {if (aa[ri][3] == 5) v == 7;}
  function new();
    qa[0] = '{1};
    qa[1] = '{4, 5};
    aa[0][1] = 1;
    aa[1][3] = 5;
  endfunction
endclass

// A handle compared with null in a guard reads null out of range, no evaluation error
class GuardHandle;
  rand bit [3:0] v;
  GuardHandle ha[2];
  int k = 5;
  constraint c {
    if (ha[k] != null) v == 7;
    else v == 9;
  }
endclass

class GuardLocal;
  rand bit [3:0] v;
endclass

// Read by a guard condition in the body of a 'with', at the index of each element
class GuardWith;
  rand bit [3:0] v;
  bit [3:0] st[3] = '{1, 2, 3};
  bit [3:0] w[2] = '{0, 0};
  constraint c {
    if (st.sum() with (int'(st[item.index])) > 100) v == 7;
    else v == 9;
  }
  constraint c_short {if (st.sum() with (int'(w[item.index])) == 0) v == 9;}
endclass

// Read by a guard condition: a dynamic array, and associative arrays with and without a default
class GuardDyn;
  rand bit [3:0] v;
  bit [3:0] sd[] = '{1, 2};
  int k = 5;
  constraint c {if (sd[k] == 0) v == 7;}
endclass

class GuardKeyDefault;
  rand bit [3:0] v;
  bit [3:0] sa[int];
  constraint c {
    if (sa[7] == 5) v == 3;
    else v == 4;
  }
  function new();
    sa = '{default: 4'd5};
  endfunction
endclass

// An element of a random array, read by a guard condition, is a random operand of the guard,
// read as the value of Table 7-1, or the default, not an evaluation error (IEEE 1800-2023
// 18.5.12)
class GuardRandKey;
  rand bit [3:0] v;
  rand bit [3:0] ra[int];
  rand bit [3:0] rd[int];
  rand bit [3:0] rf[3];
  int k = 5;
  constraint c {
    if (ra[9] == 0) v == 1;
  }
  constraint c_def {
    if (rd[9] == 2) v == 2;
  }
  constraint c_fixed {
    if (rf[k] == 0) v == 3;
  }
  function new();
    ra[0] = 1;
    rd = '{default: 4'd2};
  endfunction
endclass

module t;
  int randomize_result;

  initial begin
    begin
      automatic Fixed fixed = new;
      randomize_result = fixed.randomize();
      `checkd(randomize_result, 1);
      `checkd(fixed.v, 0);
    end
    begin
      automatic Dyn dyn = new;
      randomize_result = dyn.randomize();
      `checkd(randomize_result, 1);
      `checkd(dyn.d.size(), 3);
      `checkd(dyn.v, 0);
    end
    begin
      automatic Queue queue = new;
      randomize_result = queue.randomize();
      `checkd(randomize_result, 1);
      `checkd(queue.v, 0);
    end
    begin
      automatic StateQueue stateQueue = new;
      randomize_result = stateQueue.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateQueue.v, 0);
    end
    begin
      automatic StateIndex stateIndex = new;
      randomize_result = stateIndex.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateIndex.v, 0);
    end
    begin
      automatic Soft soft_ = new;
      randomize_result = soft_.randomize();
      `checkd(randomize_result, 1);
      `checkd(soft_.v, 0);
    end
    begin
      automatic Packed packed_ = new;
      randomize_result = packed_.randomize();
      `checkd(randomize_result, 1);
      `checkd(packed_.v[0], 0);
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
      `checkd(randomize_result, 1);
      `checkd(guardCond.v, 7);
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
      `checkd(randomize_result, 1);
      `checkd(guardRand.v, 7);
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
      guardRandom.force_g = 1;
      randomize_result = guardRandom.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardRandom.v, 7);
    end
    begin
      automatic GuardRandomState guardRandomState = new;
      repeat (5) begin
        randomize_result = guardRandomState.randomize();
        `checkd(randomize_result, 1);
        `checkd(guardRandomState.v, guardRandomState.g ? 0 : 9);
      end
    end
    begin
      automatic SelectRandom selectRandom = new;
      selectRandom.force_g = 1;
      randomize_result = selectRandom.randomize();
      `checkd(randomize_result, 1);
      `checkd(selectRandom.v, 0);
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
      automatic DistItem distItem = new;
      randomize_result = distItem.randomize();
      `checkd(randomize_result, 1);
      `checkd(distItem.v == 0 || distItem.v == 7, 1);
    end
    begin
      automatic DistItemRand distItemRand = new;
      randomize_result = distItemRand.randomize();
      `checkd(randomize_result, 1);
      `checkd(distItemRand.v == 0 || distItemRand.v >= 8, 1);
    end
    begin
      automatic DistItemWeight distItemWeight = new;
      randomize_result = distItemWeight.randomize();
      `checkd(randomize_result, 1);
      `checkd(distItemWeight.v == 0 || distItemWeight.v == 7, 1);
    end
    begin
      automatic DistItemInRange distItemInRange = new;
      repeat (10) begin
        randomize_result = distItemInRange.randomize();
        `checkd(randomize_result, 1);
        `checkd(distItemInRange.v == 2 || distItemInRange.v == 7, 1);
      end
    end

    begin
      automatic GuardRandomOperand guardRandomOperand = new;
      randomize_result = guardRandomOperand.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic ValueImplies valueImplies = new;
      automatic StateImplies stateImplies = new;
      automatic SoftImplies softImplies = new;
      automatic SoftGuard softGuard = new;
      automatic StateGuardImplies stateGuardImplies = new;
      automatic NestedImplies nestedImplies = new;
      randomize_result = valueImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(valueImplies.v[1:0], 2'b10);
      randomize_result = softImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(softImplies.v, 7);
      randomize_result = softGuard.randomize();
      `checkd(randomize_result, 0);
      randomize_result = stateImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateImplies.v[0], 0);
      stateImplies.k = 0;
      randomize_result = stateImplies.randomize();
      `checkd(randomize_result, 1);
      `checkd(stateImplies.v[0], 1);
      randomize_result = stateGuardImplies.randomize();
      `checkd(randomize_result, 0);
      randomize_result = nestedImplies.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardFixedQueue guardFixedQueue = new;
      randomize_result = guardFixedQueue.randomize();
      `checkd(randomize_result, 0);
      guardFixedQueue.k = 1;
      randomize_result = guardFixedQueue.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardFixedQueue.v, 7);
      guardFixedQueue.j = 2;
      randomize_result = guardFixedQueue.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic ValueCondSelect valueCondSelect = new;
      automatic GuardRandomElse guardRandomElse = new;
      automatic PackedSelect packedSelect = new;
      randomize_result = valueCondSelect.randomize();
      `checkd(randomize_result, 1);
      `checkd(valueCondSelect.v, 4);
      randomize_result = guardRandomElse.randomize();
      `checkd(randomize_result, 0);
      randomize_result = packedSelect.randomize();
      `checkd(randomize_result, 1);
      `checkd(packedSelect.v, 3);
      `checkd(packedSelect.w, 7);
      `checkd(packedSelect.x, 7);
      `checkd(packedSelect.y, 7);
    end
    begin
      automatic GuardRandomReceiver guardRandomReceiver = new;
      automatic GuardHandle guardHandle = new;
      automatic GuardLocal guardLocal = new;
      randomize_result = guardRandomReceiver.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardRandomReceiver.v, 7);
      randomize_result = guardHandle.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardHandle.v, 9);
      // A variable reset has no default any more
      for (int n = 0; n < 2; ++n) begin
        automatic bit [3:0] la[int];
        if (n == 0) la = '{default: 4'd6};
        randomize_result = guardLocal.randomize() with {
          if (la[3] == 6) v == 7;
          else v == 9;
        };
        `checkd(randomize_result, int'(n == 0));
      end
    end
    begin
      automatic GuardWith guardWith = new;
      guardWith.c_short.constraint_mode(0);
      randomize_result = guardWith.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardWith.v, 9);
      guardWith.c_short.constraint_mode(1);
      randomize_result = guardWith.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      automatic GuardOuter guardOuter = new;
      automatic GuardBack guardBack = new;
      randomize_result = guardOuter.randomize();
      `checkd(randomize_result, 0);
      guardOuter.k = 1;
      randomize_result = guardOuter.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardOuter.v, 7);
      randomize_result = guardBack.randomize();
      `checkd(randomize_result, 0);
      guardBack.k = 1;
      randomize_result = guardBack.randomize();
      `checkd(randomize_result, 1);
    end
    begin
      automatic GuardMember guardMember = new;
      randomize_result = guardMember.randomize();
      `checkd(randomize_result, 0);
      guardMember.k = 1;
      randomize_result = guardMember.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardMember.v, 7);
    end
    begin
      automatic GuardDyn guardDyn = new;
      automatic GuardKeyDefault guardKeyDefault = new;
      automatic GuardRandKey guardRandKey = new;
      randomize_result = guardDyn.randomize();
      `checkd(randomize_result, 0);
      // A key that does not exist reads the default given
      randomize_result = guardKeyDefault.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardKeyDefault.v, 3);
      `checkd(guardKeyDefault.sa.num(), 0);
      // Of a random array, without a default, or with one, or of fixed size
      guardRandKey.c_def.constraint_mode(0);
      guardRandKey.c_fixed.constraint_mode(0);
      randomize_result = guardRandKey.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardRandKey.v, 1);
      guardRandKey.c.constraint_mode(0);
      guardRandKey.c_def.constraint_mode(1);
      randomize_result = guardRandKey.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardRandKey.v, 2);
      guardRandKey.c_def.constraint_mode(0);
      guardRandKey.c_fixed.constraint_mode(1);
      randomize_result = guardRandKey.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardRandKey.v, 3);
      `checkd(guardRandKey.rd.num(), 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
