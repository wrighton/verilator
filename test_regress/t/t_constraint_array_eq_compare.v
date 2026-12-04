// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each draw differs from the previous one
class FrameItem;
  rand bit [7:0] frame[4][4];
  bit [7:0] last_frame[4][4];
  bit has_prev;
  constraint c {if (has_prev) frame != last_frame;}
  function void post_randomize();
    last_frame = frame;
    has_prev = 1;
  endfunction
endclass

class EqState;
  rand bit [6:0] f[3:1][2:4];
  bit [6:0] g[3:1][2:4];
  constraint c {f == g;}
endclass

// Only the middle element is free, so the inequality must make it differ
class NeqState;
  rand bit [4:0] f[0:2];
  bit [4:0] g[0:2] = '{5'd3, 5'd17, 5'd30};
  constraint c {
    f != g;
    f[0] == g[0];
    f[2] == g[2];
  }
endclass

class RandPair;
  rand bit [2:0] f[3];
  rand bit [2:0] g[3];
  constraint c {f != g;}
endclass

// Equal in every declared element, so the inequality has no solution
class NeqUnsat;
  rand bit [3:0] f[2];
  rand bit [3:0] g[2];
  constraint c {
    f != g;
    foreach (f[i]) f[i] == g[i];
  }
endclass

// Opposite directions compare elements in the same left-to-right position
class Reversed;
  rand bit [6:0] f[1:0][3:1];
  bit [6:0] g[0:1][1:3] = '{'{7'd1, 7'd2, 7'd3}, '{7'd4, 7'd5, 7'd6}};
  rand bit [6:0] h[2:1][1:3];
  bit [6:0] k[2:1][3:1] = '{'{7'd1, 7'd2, 7'd3}, '{7'd4, 7'd5, 7'd6}};
  constraint c {
    f == g;
    h == k;
  }
endclass

class Holder;
  bit [6:0] g[3] = '{7'd9, 7'd10, 7'd11};
endclass

class MemberState;
  rand bit [6:0] f[3];
  rand Holder h = new;
  constraint c {f == h.g;}
endclass

typedef struct {bit [7:0] a[2];} s_t;

class StructMember;
  rand s_t x[2];
  constraint c {x[0].a != x[1].a;}
endclass

class Plain;
  rand bit [6:0] f[2][3];
endclass

module t;
  initial begin
    int randomize_result;
    begin
      FrameItem item;
      bit [7:0] prev[4][4];
      item = new;
      repeat (10) begin
        prev = item.frame;
        randomize_result = item.randomize();
        `checkd(randomize_result, 1);
        `checkd(item.frame != prev, 1);
      end
    end
    begin
      EqState obj;
      obj = new;
      repeat (5) begin
        foreach (obj.g[i, j]) obj.g[i][j] = 7'($urandom);
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.f == obj.g, 1);
      end
    end
    begin
      NeqState obj;
      int seen[bit [4:0]];
      obj = new;
      repeat (20) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.f[0], 5'd3);
        `checkd(obj.f[2], 5'd30);
        `checkd(obj.f[1] != 5'd17, 1);
        seen[obj.f[1]] = 1;
      end
      `checkd(seen.size() > 1, 1);
    end
    begin
      RandPair obj;
      obj = new;
      obj.g = '{3'd1, 3'd6, 3'd3};
      obj.g.rand_mode(0);
      repeat (20) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.f != obj.g, 1);
        `checkd(obj.g == '{3'd1, 3'd6, 3'd3}, 1);
      end
      obj.g.rand_mode(1);
      repeat (20) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.f != obj.g, 1);
      end
    end
    begin
      NeqUnsat obj;
      obj = new;
      randomize_result = obj.randomize();
      `checkd(randomize_result, 0);
    end
    begin
      Reversed obj;
      obj = new;
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.f == obj.g, 1);
      `checkd(obj.f[1][3], 7'd1);
      `checkd(obj.f[0][1], 7'd6);
      `checkd(obj.h == obj.k, 1);
      `checkd(obj.h[2][1], 7'd1);
      `checkd(obj.h[1][3], 7'd6);
    end
    begin
      MemberState obj;
      obj = new;
      randomize_result = obj.randomize();
      `checkd(randomize_result, 1);
      `checkd(obj.f == obj.h.g, 1);
    end
    begin
      StructMember obj;
      obj = new;
      repeat (5) begin
        randomize_result = obj.randomize();
        `checkd(randomize_result, 1);
        `checkd(obj.x[0].a != obj.x[1].a, 1);
      end
    end
    begin
      Plain obj;
      bit [6:0] g[2][3];
      obj = new;
      g = '{'{7'd1, 7'd2, 7'd3}, '{7'd4, 7'd5, 7'd6}};
      randomize_result = obj.randomize() with {f == g;};
      `checkd(randomize_result, 1);
      `checkd(obj.f == g, 1);
      randomize_result = obj.randomize() with {
        f != g;
        f[0] == g[0];
        f[1][0] == g[1][0];
        f[1][2] == g[1][2];
      };
      `checkd(randomize_result, 1);
      `checkd(obj.f[1][1] != 7'd5, 1);
    end
    begin
      bit [5:0] f[2];
      bit [5:0] g[2];
      g = '{6'd7, 6'd8};
      randomize_result = std::randomize(f) with {f == g;};
      `checkd(randomize_result, 1);
      `checkd(f == g, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
