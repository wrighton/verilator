// DESCRIPTION: Verilator: Weighted dist draws by edition, merged, and under disable soft
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(got, exp) do if ((got) !== (exp)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (got), (exp)); `stop; end while (0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Of the range, x >= 2 leaves 2 and 3. IEEE 1800-2023 18.5.3 weighs the range as a whole,
// 4 against 2, so P(4) = 1/3; IEEE 1800-2017 weighs each value, 1 + 1 against 2, so 1/2.
class Edition;
  rand bit [7:0] x, offset;
  constraint c {
    offset == 0;
    x >= 8'd2;
    (x + offset) dist {[8'd0:8'd3] := 1, 8'd4 := 2};
  }
endclass

class Inner;
  rand bit [7:0] v, offset;
  constraint c {
    offset == 0;
    (v + offset) dist {8'd1 := 1, 8'd2 := 9};
  }
endclass

// A derived class with constraints of its own, whose object the holder solves by merging
class InnerDerived extends Inner;
  constraint c_derived {v != 8'd0;}
endclass

// The constraints of the rand member object are solved with the holder's
class Outer;
  rand Inner inner;
  rand bit [7:0] w;
  constraint c {w == inner.v;}
  function new;
    InnerDerived derived = new;
    inner = derived;
  endfunction
endclass

// A soft dist a disable soft drops only where its guard holds (IEEE 1800-2023 18.5.13.2)
class Guarded;
  rand bit drop;
  rand bit [7:0] x, offset;
  constraint c {
    offset == 0;
    soft (x + offset) dist {8'd1 := 1, 8'd2 := 9};
    if (drop) disable soft x;
    x inside {[8'd1 : 8'd200]};
  }
endclass

module t;
  initial begin
    begin
      automatic Edition obj = new;
      int fours, ok;
      fours = 0;
      obj.srandom(41);
      repeat (1000) begin
        ok = obj.randomize();
        `checkd(ok, 1);
        `checkd((obj.x inside {[8'd2:8'd4]}), 1'b1);
        fours += int'(obj.x == 8'd4);
      end
`ifdef TEST_1800_2017
      `check_range(fours, 435, 565)
`else
      `check_range(fours, 265, 400)
`endif
    end
    begin
      automatic Outer obj = new;
      int twos, ok;
      twos = 0;
      obj.srandom(43);
      repeat (200) begin
        ok = obj.randomize();
        `checkd(ok, 1);
        `checkd(obj.w, obj.inner.v);
        `checkd((obj.inner.v inside {8'd1, 8'd2}), 1'b1);
        twos += int'(obj.inner.v == 8'd2);
      end
      // Expected 180 of 200
      `check_range(twos, 160, 196)
    end
    begin
      automatic Guarded obj = new;
      int kept, twos, dropped, members, ok;
      kept = 0;
      twos = 0;
      dropped = 0;
      members = 0;
      obj.srandom(47);
      repeat (400) begin
        ok = obj.randomize();
        `checkd(ok, 1);
        if (obj.drop) begin
          ++dropped;
          members += int'(obj.x inside {8'd1, 8'd2});
        end
        else begin
          ++kept;
          `checkd((obj.x inside {8'd1, 8'd2}), 1'b1);
          twos += int'(obj.x == 8'd2);
        end
      end
      // Nine in ten of those kept, within 4.5 standard deviations
      `check_range(twos, kept * 9 / 10 - 3 * int'($sqrt(real'(kept))) / 2,
                   kept * 9 / 10 + 3 * int'($sqrt(real'(kept))) / 2)
      `check_range(dropped, 100, 300)
      `check_range(members, 0, dropped / 10)
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
