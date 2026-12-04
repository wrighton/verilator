// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// exists() of an associative array whose keys a constraint does not randomize holds for a random
// key exactly when the key is one the array has (IEEE 1800-2023 7.9.3, 18.4)

class Alloc;
  int unsigned used[int unsigned];
  function int unsigned alloc();
    int unsigned key;
    int ok;
    ok = std::randomize(key) with {
      key < 32;
      !used.exists(key);
    };
    if (ok == 0) return 32;
    used[key] = 1;
    return key;
  endfunction
endclass

class Member;
  int used[int];
  rand int x;
  constraint c_x {
    x inside {[-4 : 3]};
    !used.exists(x);
  }
endclass

class Keys;
  int used[int];
endclass

class Guarded;
  rand int x;
  Keys k;
  constraint c_x {
    x inside {[0 : 3]};
    if (k != null) !k.used.exists(x);
  }
endclass

class Elems;
  int used[longint];
  rand longint q[3];
  constraint c_q {
    foreach (q[i]) {
      q[i] inside {[-3 : 3]};
      used.exists(q[i]);
    }
  }
endclass

module t;
  initial begin
    begin : alloc_case
      Alloc a;
      int unsigned key;
      a = new;
      // Every free key once, then none is left
      for (int i = 0; i < 32; ++i) begin
        key = a.alloc();
        `checkd(key < 32, 1);
      end
      `checkd(a.used.num(), 32);
      key = a.alloc();
      `checkd(key, 32);
    end
    begin : present_case
      int unsigned keys[int unsigned];
      int unsigned x;
      int ok;
      for (int i = 0; i < 12; ++i) keys[3 * i] = 1;
      repeat (40) begin
        ok = std::randomize(x) with {
          x < 64;
          keys.exists(x);
        };
        `checkd(ok, 1);
        `checkd(keys.exists(x), 1);
      end
      repeat (40) begin
        ok = std::randomize(x) with {
          x < 36;
          !keys.exists(x);
        };
        `checkd(ok, 1);
        `checkd(keys.exists(x), 0);
      end
    end
    begin : empty_case
      bit [7:0] keys[bit [7:0]];
      bit [7:0] y;
      int ok;
      ok = std::randomize(y) with {keys.exists(y);};
      `checkd(ok, 0);
      ok = std::randomize(y) with {!keys.exists(y);};
      `checkd(ok, 1);
      for (int i = 0; i < 256; ++i) keys[8'(i)] = 1;
      ok = std::randomize(y) with {!keys.exists(y);};
      `checkd(ok, 0);
      keys.delete(8'd77);
      ok = std::randomize(y) with {!keys.exists(y);};
      `checkd(ok, 1);
      `checkd(y, 77);
    end
    begin : nested_case
      int unsigned keys[int unsigned][int unsigned];
      int unsigned x, r;
      int ok;
      keys[0][5] = 1;
      keys[1][3] = 1;
      repeat (20) begin
        r = 0;
        ok = std::randomize(x, r) with {
          r == 1;
          x inside {3, 5};
          !keys[r].exists(x);
        };
        `checkd(ok, 1);
        `checkd(x, 5);
      end
    end
    begin : one_case
      int unsigned keys[int unsigned];
      int unsigned x;
      int ok;
      keys[3] = 1;
      repeat (20) begin
        ok = std::randomize(x) with {
          x < 5;
          !keys.exists(x);
        };
        `checkd(ok, 1);
        `checkd(x == 3, 0);
        ok = std::randomize(x) with {
          x < 5;
          keys.exists(x);
        };
        `checkd(ok, 1);
        `checkd(x, 3);
      end
    end
    begin : selected_case
      int unsigned keys[int unsigned][int unsigned];
      int unsigned x;
      int ok;
      keys[2][5] = 1;
      keys[2][6] = 1;
      keys[3][1] = 1;
      repeat (20) begin
        ok = std::randomize(x) with {
          x < 10;
          keys[2].exists(x);
        };
        `checkd(ok, 1);
        `checkd(x == 5 || x == 6, 1);
      end
    end
    begin : member_case
      Member m;
      int ok;
      m = new;
      m.used[-4] = 0;
      m.used[-2] = 0;
      m.used[0] = 0;
      m.used[1] = 0;
      m.used[3] = 0;
      repeat (40) begin
        ok = m.randomize();
        `checkd(ok, 1);
        `checkd(m.x == -3 || m.x == -1 || m.x == 2, 1);
      end
    end
    begin : guarded_case
      Guarded g;
      int ok;
      g = new;
      repeat (10) begin
        ok = g.randomize();
        `checkd(ok, 1);
      end
      g.k = new;
      g.k.used[0] = 0;
      g.k.used[1] = 0;
      g.k.used[3] = 0;
      repeat (10) begin
        ok = g.randomize();
        `checkd(ok, 1);
        `checkd(g.x, 2);
      end
    end
    begin : elems_case
      Elems e;
      int ok;
      e = new;
      e.used[-3] = 0;
      e.used[2] = 0;
      repeat (20) begin
        ok = e.randomize();
        `checkd(ok, 1);
        foreach (e.q[i]) `checkd(e.q[i] == -3 || e.q[i] == 2, 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
