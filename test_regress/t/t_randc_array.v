// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each element of a randc array no constraint reads cycles on its own (IEEE 1800-2023 18.4)

typedef enum bit [1:0] {
  RED,
  GREEN,
  BLUE
} color_t;

class Arrays;
  randc bit [1:0] fixed[3];
  randc bit [1:0] grid[2][3];
  randc bit [1:0] queue[$];
  randc bit [1:0] dyn[];
  randc bit [1:0] assoc[int];
  randc bit [1:0] named[string];
  randc bit [1:0] wild[*];
  randc color_t colors[2];
  function new();
    queue = '{0, 0, 0};
    dyn = new[3];
    assoc[5] = 0;
    assoc[9] = 0;
    assoc[-2] = 0;
    named["x"] = 0;
    named["yy"] = 0;
    wild[3] = 0;
    wild[40] = 0;
  endfunction
endclass

// With a constraint on another variable
class Mixed;
  rand int x;
  randc logic [1:0] tags[2];
  constraint c {
    x > 0;
    x < 5;
  }
endclass

// Elements with a rand_mode each
class Paused;
  randc bit [1:0] arr[3];
endclass

// Each window of a cycle's length draws no value twice
class CycleCheck;
  int len;
  int count;
  bit [3:0] seen;
  function new(int len);
    this.len = len;
  endfunction
  function void draw(int value);
    if (count % len == 0) seen = 0;
    `checkd(seen[value], 0);
    seen[value] = 1;
    ++count;
  endfunction
endclass

module t;
  CycleCheck checks[string];

  // The cycle of the element of a name, of len values
  function automatic void draw(string name, int len, int value);
    if (!checks.exists(name)) checks[name] = new(len);
    checks[name].draw(value);
  endfunction

  initial begin
    automatic Arrays a = new;
    automatic Mixed mx = new;
    int randomize_result;
    for (int k = 0; k < 30; ++k) begin
      // Elements added in the middle of a cycle start their own, and the others go on
      if (k == 14) begin
        a.queue.push_back(0);
        a.dyn = new[4] (a.dyn);
        a.assoc[7] = 0;
        a.named["z"] = 0;
        a.wild[9] = 0;
      end
      randomize_result = a.randomize();
      `checkd(randomize_result, 1);
      foreach (a.fixed[i]) draw($sformatf("fixed%0d", i), 4, int'(a.fixed[i]));
      foreach (a.grid[i, j]) draw($sformatf("grid%0d_%0d", i, j), 4, int'(a.grid[i][j]));
      foreach (a.queue[i]) draw($sformatf("queue%0d", i), 4, int'(a.queue[i]));
      foreach (a.dyn[i]) draw($sformatf("dyn%0d", i), 4, int'(a.dyn[i]));
      foreach (a.assoc[i]) draw($sformatf("assoc%0d", i), 4, int'(a.assoc[i]));
      foreach (a.named[i]) draw({"named", i}, 4, int'(a.named[i]));
      draw("wild3", 4, int'(a.wild[3]));
      draw("wild40", 4, int'(a.wild[40]));
      if (a.wild.exists(9)) draw("wild9", 4, int'(a.wild[9]));
      foreach (a.colors[i]) draw($sformatf("colors%0d", i), 3, int'(a.colors[i]));
      randomize_result = mx.randomize();
      `checkd(randomize_result, 1);
      foreach (mx.tags[i]) draw($sformatf("tags%0d", i), 4, int'(mx.tags[i]));
    end
    `checkd(checks.size(), 31);

    // An element whose rand_mode is off keeps its value, and its cycle goes on once it is back on
    begin
      automatic Paused ps = new;
      bit [1:0] kept;
      for (int k = 0; k < 24; ++k) begin
        if (k == 5) ps.arr[1].rand_mode(0);
        if (k == 9) ps.arr[1].rand_mode(1);
        kept = ps.arr[1];
        randomize_result = ps.randomize();
        `checkd(randomize_result, 1);
        foreach (ps.arr[i]) begin
          if (i == 1 && k >= 5 && k < 9) begin
            `checkd(ps.arr[1], kept);
          end else begin
            draw($sformatf("paused%0d", i), 4, int'(ps.arr[i]));
          end
        end
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
