// DESCRIPTION: Verilator: Weighted dist draws of elements the soft constraints fix
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(got, exp) do if ((got) !== (exp)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (got), (exp)); `stop; end while (0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// The soft constraints fit the dists and the hard constraints, so they fix a, b, d but d[0],
// e[0] and f (IEEE 1800-2023 18.5.13). The other elements weigh their dist's items as given
// (IEEE 1800-2023 18.5.3): c, which only differs from b, takes 0 in half the calls, d[0] 0 to
// 7 in half, and e but e[0] 0 to 63 in a quarter.
class Fixed;
  rand bit [6:0] a[];
  rand bit [6:0] b[];
  rand bit [6:0] c[];
  rand bit [6:0] d[];
  rand bit [6:0] e[];
  rand bit [64:0] f[];
  rand bit [3:0] x;
  constraint c_mix {
    foreach (a[i]) {
      a[i] dist {
        [7'd0 : 7'd7] :/ 1,
        [7'd8 : 7'd15] :/ 1
      };
      b[i] dist {
        7'd0 := 1,
        [7'd1 : 7'd127] :/ 3
      };
      soft a[i] == 7'd3;
      soft b[i] == a[i] + 7'd1;
      a[i] != b[i];
      c[i] dist {
        7'd0 :/ 1,
        [7'd1 : 7'd9] :/ 1
      };
      c[i] != b[i];
      d[i] dist {
        [7'd0 : 7'd7] :/ 1,
        [7'd8 : 7'd15] :/ 1
      };
      if (i > 0) soft d[i] == 7'd5;
      e[i] dist {
        [7'd0 : 7'd63] :/ 1,
        [7'd64 : 7'd127] :/ 3
      };
      if (i == 0) soft e[i] == 7'd5;
      f[i] dist {
        [65'd0 : 65'd60] :/ 2,
        [65'd90 : 65'd200] :/ 5
      };
      soft f[i] == 65'd7;
    }
    f[x] < 65'd200;
  }
  function new(int elements);
    a = new[elements];
    b = new[elements];
    c = new[elements];
    d = new[elements];
    e = new[elements];
    f = new[elements];
  endfunction
  function void check();
    foreach (a[i]) begin
      `checkd(a[i], 7'd3);
      `checkd(b[i], 7'd4);
      `checkd((c[i] <= 7'd9), 1'b1);
      `checkd((c[i] != 7'd4), 1'b1);
      `checkd((d[i] <= 7'd15), 1'b1);
      if (i > 0) `checkd(d[i], 7'd5);
      if (i == 0) `checkd(e[i], 7'd5);
      `checkd(f[i], 65'd7);
    end
  endfunction
endclass

// The constraints fix a, but its last element if last_free, and c weighs its items as given
class Paused;
  rand bit [30:0] a[40];
  rand bit [30:0] c[8];
  bit last_free;
  constraint c_mix {
    foreach (a[i]) a[i] dist {[31'd0 : 31'd65535] :/ 1};
    foreach (a[i]) if (i < 39 || !last_free) a[i] == 31'(i) + 31'(last_free);
    foreach (c[i]) {
      c[i] dist {[31'd0 : 31'd65535] :/ 1};
      (c[i] & 31'd7) == 31'(i);
    }
  }
endclass

// The constraints fix a
class Once;
  rand bit [30:0] a[];
  bit [30:0] state;
  constraint c_mix {
    foreach (a[i]) {
      a[i] dist {[31'd0 : 31'd65535] :/ 1};
      a[i] == 31'(i) + state;
    }
  }
  function new(int elements);
    a = new[elements];
  endfunction
endclass

// The hard constraints fix a, so x, drawn after a[15], is 0 but in one call in a million
class Witness;
  rand bit [14:0] a[34];
  rand bit [6:0] x, y;
  constraint c_mix {
    foreach (a[i]) if (i < 16) a[i] dist {[15'd0 : 15'd32767] :/ 1};
    x dist {
      7'd0 := 1000000,
      7'd1 := 1
    };
    foreach (a[i]) if (i >= 16) a[i] dist {[15'd0 : 15'd32767] :/ 1};
    y dist {
      7'd0 := 1,
      7'd1 := 1000000
    };
    foreach (a[i]) a[i] == 15'd3;
  }
endclass

// The constraints fix no element, but leave few values of each item, in a of the only one and
// none of them the one the soft constraint asks for (IEEE 1800-2023 18.5.13). No value drawn of
// it fits but in one try in 100 million, so whatever solution a solver finds, a looks fixed
class Sparse;
  rand bit [30:0] a[40];
  rand bit [30:0] b[40];
  bit [30:0] state;
  constraint c_mix {
    foreach (a[i]) {
      a[i] dist {[31'd0 : 31'd2000000000] :/ 1};
      (a[i] & 31'h3ffffff) == 31'(i);
      if (i == 0) a[i] % 31'd3 != 31'd1;
      soft a[i] == 31'd70000;
      a[i] != state;
    }
    foreach (b[i]) {
      b[i] dist {
        [31'd0 : 31'd9999] :/ 1,
        [31'd10000 : 31'd19999] :/ 1
      };
      (b[i] & 31'd255) == 31'(i);
    }
  }
endclass

// Over 4.5 standard deviations of a count of n trials of chance 1 / den
`define check_count(count, n, den) \
  `check_range(count, (n) / (den) - int'(4.5 * $sqrt(real'(n) * ((den) - 1)) / (den)), \
               (n) / (den) + int'(4.5 * $sqrt(real'(n) * ((den) - 1)) / (den)))

module t;
  // Test: many elements, c by its weight
  initial begin
    int elements, zeros, ok;
    if ($test$plusargs("each")) begin
      if (!$value$plusargs("elements=%d", elements)) elements = 100;
      begin
        automatic Fixed obj = new(elements);
        obj.srandom(7);
        zeros = 0;
        repeat (3) begin
          ok = obj.randomize() with {x != 4'd9;};
          `checkd(ok, 1);
          obj.check();
          foreach (obj.c[i]) zeros += int'(obj.c[i] == 7'd0);
        end
        `check_count(zeros, 3 * elements, 2)
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: objects randomized once
  initial begin
    int elements, ok;
    if ($test$plusargs("once")) begin
      if (!$value$plusargs("elements=%d", elements)) elements = 100;
      for (int state = 0; state < 36; ++state) begin
        automatic Once obj = new(elements);
        obj.state = 31'(state);
        ok = obj.randomize();
        `checkd(ok, 1);
        foreach (obj.a[i]) `checkd(obj.a[i], 31'(i + state));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: x drawn by its weight, whatever checks are cut short
  initial begin
    if ($test$plusargs("witness")) begin
      automatic Witness obj = new;
      int ok;
      obj.srandom(7);
      repeat (2) begin
        ok = obj.randomize();
        `checkd(ok, 1);
        foreach (obj.a[i]) `checkd(obj.a[i], 15'd3);
        `checkd(obj.x, 7'd0);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: a randomize() of few values of each dist item, called again
  initial begin
    if ($test$plusargs("sparse")) begin
      automatic Sparse obj = new;
      int ok;
      obj.srandom(7);
      repeat ($test$plusargs(
          "state"
      ) ? 12 : 3) begin
        if ($test$plusargs("state")) begin
          obj.state++;
          ok = obj.randomize() with {a[0] != 31'd256;};
        end
        else begin
          ok = obj.randomize();
        end
        `checkd(ok, 1);
        foreach (obj.a[i]) begin
          `checkd((obj.a[i] & 31'h3ffffff), 31'(i));
          if (i == 0) `checkd((obj.a[i] % 31'd3 != 31'd1), 1'b1);
          `checkd((obj.a[i] <= 31'd2000000000), 1'b1);
          `checkd((obj.b[i] & 31'd255), 31'(i));
          `checkd((obj.b[i] <= 31'd19999), 1'b1);
        end
      end
      begin
        automatic Sparse other = new;  // Of the same constraints as obj without state
        other.srandom(7);
        repeat (2) begin
          ok = other.randomize();
          `checkd(ok, 1);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: the same values once seeded, whatever calls the object made before (IEEE 1800-2023
  // 18.13.3), and of a copy as of the object
  initial begin
    if ($test$plusargs("paused")) begin
      automatic Paused used = new;
      automatic Paused fresh = new;
      int ok;
      used.last_free = 1'b1;
      repeat (2) begin
        ok = used.randomize();
        `checkd(ok, 1);
      end
      used.last_free = 1'b0;
      begin
        automatic Paused copied = new used;
        repeat (2) begin
          ok = used.randomize();
          `checkd(ok, 1);
          ok = copied.randomize();
          `checkd(ok, 1);
          foreach (used.c[i]) `checkd(copied.c[i], used.c[i]);
        end
      end
      used.srandom(5);
      fresh.srandom(5);
      repeat (3) begin
        ok = used.randomize();
        `checkd(ok, 1);
        ok = fresh.randomize();
        `checkd(ok, 1);
        foreach (used.a[i]) `checkd(used.a[i], 31'(i));
        foreach (used.c[i]) `checkd(used.c[i], fresh.c[i]);
      end
      // The values after a state is read repeat once it is set, in the object or another (IEEE
      // 1800-2023 18.13.4, 18.13.5), be a call before in vain or not, or a state read between
      for (int last_free = 0; last_free < 2; ++last_free) begin
        automatic Paused other = new;
        automatic string state;
        bit [30:0] c[3][8];
        used.srandom(6);
        used.last_free = 1'(last_free);
        repeat (2) begin
          ok = used.randomize();
          `checkd(ok, 1);
        end
        used.last_free = 1'b0;
        state = used.get_randstate();
        foreach (c[i]) begin
          ok = used.randomize();
          `checkd(ok, 1);
          c[i] = used.c;
          if (used.get_randstate() == state) `stop;
        end
        used.set_randstate(state);
        other.set_randstate(state);
        foreach (c[i]) begin
          ok = used.randomize();
          `checkd(ok, 1);
          ok = other.randomize();
          `checkd(ok, 1);
          foreach (c[, j]) begin
            `checkd(used.c[j], c[i][j]);
            `checkd(other.c[j], c[i][j]);
          end
        end
      end
      // Seeded again, an object draws as one whose state was never read
      begin
        automatic Paused other = new;
        used.srandom(8);
        other.srandom(8);
        repeat (3) begin
          ok = used.randomize();
          `checkd(ok, 1);
          ok = other.randomize();
          `checkd(ok, 1);
          foreach (used.c[i]) `checkd(other.c[i], used.c[i]);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Test: one free element of c, d and e by its weight, over many calls
  initial begin
    int calls, zeros, low, elow, ok;
    if (!$test$plusargs(
            "each"
        ) && !$test$plusargs(
            "witness"
        ) && !$test$plusargs(
            "sparse"
        ) && !$test$plusargs(
            "paused"
        ) && !$test$plusargs(
            "once"
        )) begin
      calls = 100;
      begin
        automatic Fixed obj = new(40);
        obj.srandom(11);
        zeros = 0;
        low = 0;
        elow = 0;
        repeat (calls) begin
          ok = obj.randomize();
          `checkd(ok, 1);
          obj.check();
          zeros += int'(obj.c[3] == 7'd0);
          low += int'(obj.d[0] <= 7'd7);
          elow += int'(obj.e[3] <= 7'd63);
        end
        `check_count(zeros, calls, 2)
        `check_count(low, calls, 2)
        `check_count(elow, calls, 4)
      end
      // The same values for the same seed, whatever calls came before (IEEE 1800-2023 18.14)
      begin
        automatic Fixed first = new(41);
        automatic Fixed again = new(41);
        first.srandom(5);
        ok = first.randomize();
        `checkd(ok, 1);
        again.srandom(5);
        ok = again.randomize();
        `checkd(ok, 1);
        foreach (first.c[i]) begin
          `checkd(again.c[i], first.c[i]);
          `checkd(again.e[i], first.e[i]);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
