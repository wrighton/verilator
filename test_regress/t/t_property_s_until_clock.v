// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// p s_until q and p s_until_with q check their operands on the clock ticks of the attempt
// (IEEE 1800-2023 16.12.12), sampled there (16.5.1), so decide on a clock tick. The operands
// change twice between ticks; each attempt is checked against a model of the sampled values.

module t;
  localparam int END = 200;

  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  bit [31:0] lfsr = 32'h1d872b41;
  bit a, b;
  function automatic void step();
    lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    a = lfsr[3] | lfsr[11];
    b = lfsr[7] & lfsr[19];
  endfunction
  // A change just after each tick, and the value the next tick samples a little later
  always @(posedge clk) begin
    #1 step();
    #3 step();
  end

  bit ha[END + 1], hb[END + 1];
  always @(posedge clk) begin
    if (cyc <= END) begin
      ha[cyc] = a;
      hb[cyc] = b;
    end
  end

  // The decisions up to the tick of END, each on a tick
  int n_pass1 = 0, n_fail1 = 0, n_pass2 = 0, n_fail2 = 0, n_offtick = 0;
  // The decisions on each tick
  int pass1_at[END + 1], fail1_at[END + 1], pass2_at[END + 1], fail2_at[END + 1];
  function automatic int tick();
    return int'(($time - 5) / 10);
  endfunction
  function automatic bit counted();
    if ($time > END * 10 + 5) return 0;
    if ($time % 10 != 5) ++n_offtick;
    return 1;
  endfunction
  assert property (@(posedge clk) a s_until b) begin
    if (counted()) begin
      ++n_pass1;
      ++pass1_at[tick()];
    end
  end
  else begin
    if (counted()) begin
      ++n_fail1;
      ++fail1_at[tick()];
    end
  end
  assert property (@(posedge clk) a s_until_with b) begin
    if (counted()) begin
      ++n_pass2;
      ++pass2_at[tick()];
    end
  end
  else begin
    if (counted()) begin
      ++n_fail2;
      ++fail2_at[tick()];
    end
  end

  // So do those of a clock of an instance in a generate block, by a hierarchical reference
  int n_pass3[2], n_fail3[2];
  for (genvar i = 0; i < 2; ++i) begin : g
    clk_src u (.clk(clk));
    assert property (@(posedge u.clk) a s_until b) begin
      if (counted()) ++n_pass3[i];
    end
    else begin
      if (counted()) ++n_fail3[i];
    end
  end

  initial begin
    automatic int p1 = 0, f1 = 0, p2 = 0, f2 = 0;
    automatic int p1_at[END + 1], f1_at[END + 1], p2_at[END + 1], f2_at[END + 1];
    repeat (END + 2) @(negedge clk);
    // Attempts decided by END: s_until passes on the first tick with b, else fails on one
    // without a; s_until_with fails on one without a, else passes on one with b
    for (int s = 0; s <= END; ++s) begin
      for (int j = s; j <= END; ++j) begin
        if (hb[j]) begin
          ++p1;
          ++p1_at[j];
          break;
        end
        if (!ha[j]) begin
          ++f1;
          ++f1_at[j];
          break;
        end
      end
      for (int j = s; j <= END; ++j) begin
        if (!ha[j]) begin
          ++f2;
          ++f2_at[j];
          break;
        end
        if (hb[j]) begin
          ++p2;
          ++p2_at[j];
          break;
        end
      end
    end
    `checkd(n_pass1, p1);
    `checkd(n_fail1, f1);
    `checkd(n_pass2, p2);
    `checkd(n_fail2, f2);
    `checkd(n_pass3[0], p1);
    `checkd(n_fail3[0], f1);
    `checkd(n_pass3[1], p1);
    `checkd(n_fail3[1], f1);
    `checkd(n_offtick, 0);
    // Each on the tick deciding it
    for (int j = 0; j <= END; ++j) begin
      `checkd(pass1_at[j], p1_at[j]);
      `checkd(fail1_at[j], f1_at[j]);
      `checkd(pass2_at[j], p2_at[j]);
      `checkd(fail2_at[j], f2_at[j]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module clk_src (
    input clk
);
endmodule
