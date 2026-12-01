// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 BRDR LIFE
// SPDX-License-Identifier: CC0-1.0

// A 'unique' constraint takes part in constraint_mode(), and a 'unique' over a
// typedef'd array resolves through the typedef.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

typedef bit [1:0] arr_t[4];

class C;
  rand arr_t arr;

  constraint uniq {unique {arr};}
endclass

// A state array, or one whose rand_mode is off, keeps its elements, which the others are
// distinct from
class StateMembers;
  rand bit [2:0] d[3];
  rand bit [2:0] r[1];
  bit [2:0] s[] = '{1, 2};
  bit [2:0] f[1] = '{3};

  constraint uniq {unique {s, d, f};}
  constraint uniq_mode {unique {r, d};}
endclass

// State arrays wider than 64 bits, of whole words and not
class StateWide;
  rand bit [69:0] d[2];
  rand bit [95:0] e[1];
  bit [69:0] s[] = '{70'h2_0000_0000_dead_beef, 70'h3f_ffff_ffff_ffff_fffe};
  bit [95:0] t[1] = '{96'h1234_5678_9abc_def0_1357_9bdf};

  constraint uniq {unique {s, d}; unique {t, e};}
  constraint pick {
    foreach (d[i]) d[i] inside {s[0], s[1], 70'h1, 70'h5};
    e[0] inside {t[0], 96'h7};
  }
endclass

// A localparam array is a member with its values too
class ParamMembers;
  localparam bit [2:0] LP[3] = '{1, 2, 3};
  rand bit [2:0] d[2];
  rand bit [2:0] s;

  constraint uniq {unique {LP, d}; unique {LP, s};}
endclass

class ParamDuplicates;
  localparam bit [2:0] DUP[2] = '{4, 4};
  rand bit [2:0] d[1];

  constraint uniq {unique {DUP, d};}
endclass

// A singular member is distinct from the values of a state array too
class StateScalar;
  rand bit [3:0] v;
  bit [3:0] s[] = '{3, 4, 5};

  constraint uniq {unique {s, v}; v inside {[3 : 6]};}
endclass

class StateDuplicates;
  rand bit [2:0] d[2];
  bit [2:0] s[] = '{1, 1};

  constraint uniq {unique {s, d};}
endclass

module t;
  localparam bit [1:0] MP[2] = '{0, 1};

  // Of std::randomize(), singular members are distinct from a localparam array's values
  initial begin
    automatic bit [1:0] a;
    automatic bit [1:0] b;
    automatic int ok;
    for (int i = 0; i < 10; ++i) begin
      ok = std::randomize(a, b) with {unique {a, b, MP};};
      `checkd(ok, 1);
      `checkh(a inside {2, 3}, 1'b1);
      `checkh(b inside {2, 3}, 1'b1);
      `checkh(a == b, 1'b0);
    end
  end

  initial begin
    automatic C c = new;
    int ok;

    // Four distinct 2-bit values are a permutation of 0..3
    for (int i = 0; i < 10; ++i) begin
      ok = c.randomize();
      `checkd(ok, 1);
      foreach (c.arr[j]) foreach (c.arr[k]) if (j != k) `checkh(c.arr[j] == c.arr[k], 1'b0);
    end
    ok = c.randomize() with {arr[0] == arr[1];};
    `checkd(ok, 0);

    // Disabled, the array is unconstrained
    c.uniq.constraint_mode(0);
    ok = c.randomize() with {arr[0] == arr[1];};
    `checkd(ok, 1);

    // Enabled again, distinctness is back
    c.uniq.constraint_mode(1);
    ok = c.randomize() with {arr[0] == arr[1];};
    `checkd(ok, 0);
    for (int i = 0; i < 10; ++i) begin
      ok = c.randomize();
      `checkd(ok, 1);
      foreach (c.arr[j]) foreach (c.arr[k]) if (j != k) `checkh(c.arr[j] == c.arr[k], 1'b0);
    end

    begin
      automatic StateMembers m = new;
      automatic StateDuplicates u = new;
      m.r[0] = 4;
      m.r.rand_mode(0);
      for (int i = 0; i < 10; ++i) begin
        ok = m.randomize();
        `checkd(ok, 1);
        `checkd(m.s[0], 1);
        `checkd(m.s[1], 2);
        `checkd(m.f[0], 3);
        `checkd(m.r[0], 4);
        foreach (m.d[j]) begin
          `checkh(m.d[j] inside {1, 2, 3, 4}, 1'b0);
          foreach (m.d[k]) if (j != k) `checkh(m.d[j] == m.d[k], 1'b0);
        end
      end
      begin
        automatic StateScalar sc = new;
        for (int i = 0; i < 10; ++i) begin
          ok = sc.randomize();
          `checkd(ok, 1);
          `checkd(sc.v, 6);
          `checkd(sc.s[2], 5);
        end
      end
      begin
        automatic StateWide sw = new;
        for (int i = 0; i < 10; ++i) begin
          ok = sw.randomize();
          `checkd(ok, 1);
          `checkh(sw.d[0] inside {70'h1, 70'h5}, 1'b1);
          `checkh(sw.d[1] inside {70'h1, 70'h5}, 1'b1);
          `checkh(sw.e[0], 96'h7);
        end
      end
      begin
        automatic ParamMembers pm = new;
        automatic ParamDuplicates pd = new;
        for (int i = 0; i < 10; ++i) begin
          ok = pm.randomize();
          `checkd(ok, 1);
          `checkh(pm.s inside {1, 2, 3}, 1'b0);
          foreach (pm.d[j]) `checkh(pm.d[j] inside {1, 2, 3}, 1'b0);
          `checkh(pm.d[0] == pm.d[1], 1'b0);
        end
        ok = pd.randomize();
        `checkd(ok, 0);
      end
      ok = u.randomize();
      `checkd(ok, 0);
      `checkd(u.s[0], 1);
      `checkd(u.s[1], 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
