// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Blocks on one clock, that write variables of each other with blocking assignments. Which runs
// first is not defined, but none runs in the middle of another, so what one block reads belongs
// together. The checks hold in either order.
module sub #(
    parameter bit FIRST = 0  // Whether the block that writes is first
) (
    input clk
);

  int cyc = 0;

  // A blocking and a nonblocking assignment read the same variable
  int value = 0;
  int sum = 0;
  int held = 0;
  if (FIRST) always @(posedge clk) value = value + 5;
  always @(posedge clk) begin
    sum = held + value;
    held <= value;
  end
  if (!FIRST) always @(posedge clk) value = value + 5;

  // The other block reads what this wrote
  int back = 1;
  int back_a = 2;
  int back_c = 3;
  if (FIRST) always @(posedge clk) back = back_c + 90;
  always @(posedge clk) begin
    back_a <= back + 4;
    back_c = back_a + 6;
  end
  if (!FIRST) always @(posedge clk) back = back_c + 90;

  // Only nonblocking assignments here, but the other block waits for what one of them reads
  int slow = 1;
  int slow_a = 0;
  int slow_b = 0;
  int slow_copy = 0;
  int slow_tmp;
  if (FIRST) begin
    always @(posedge clk) begin
      slow_tmp = slow_b;
      slow_copy <= slow_tmp;
      slow = slow + 5 + slow_tmp % 3;
    end
  end
  always @(posedge clk) begin
    if (cyc != 100) slow_a <= slow;
    slow_b <= slow;
  end
  if (!FIRST) begin
    always @(posedge clk) begin
      slow_tmp = slow_b;
      slow_copy <= slow_tmp;
      slow = slow + 5 + slow_tmp % 3;
    end
  end

  // Both blocks write the same variables, so the last to run decides, on all of them
  int last_a = 0;
  int last_b = 0;
  int last_copy = 0;
  int last_tmp;
  if (FIRST) begin
    always @(posedge clk) begin
      last_tmp = last_b;
      last_copy <= last_tmp;
      last_a <= 2 + last_tmp % 2;
      last_b <= 2 + last_tmp % 2;
    end
  end
  always @(posedge clk) begin
    if (cyc != 100) last_a <= 1;
    last_b <= 1;
  end
  if (!FIRST) begin
    always @(posedge clk) begin
      last_tmp = last_b;
      last_copy <= last_tmp;
      last_a <= 2 + last_tmp % 2;
      last_b <= 2 + last_tmp % 2;
    end
  end

  // Still split, as each block writes its own elements
  int each_a[4];
  int each_b[4];
  for (genvar i = 0; i < 4; ++i) begin
    always @(posedge clk) begin
      each_a[i] <= cyc + i;
      each_b[i] <= cyc - i;
    end
  end

  // Through a net
  int source = 0;
  wire [31:0] net = source + 7;
  logic [31:0] net2;
  always_comb net2 = net * 2;
  int net_sum = 0;
  int net_held = 0;
  if (FIRST) always @(posedge clk) source = source + 1;
  always @(posedge clk) begin
    net_sum = net_held + net;
    net_held <= net2;
  end
  if (!FIRST) always @(posedge clk) source = source + 1;

  // A net made from what the block writes keeps its value while the block runs
  int step = 0;
  wire [31:0] step_net = step + 46;
  int step_seen = 0;
  always @(posedge clk) begin
    step = step + 11;
    step_seen = step_net;
  end

  // Two variables written together are read together
  int left = 0;
  int right = 0;
  int pair_left = 0;
  int pair_right = 0;
  if (FIRST) begin
    always @(posedge clk) begin
      pair_left = left;
      pair_right <= right;
    end
  end
  always @(posedge clk) begin
    left = left + 1;
    right = right + 1;
  end
  if (!FIRST) begin
    always @(posedge clk) begin
      pair_left = left;
      pair_right <= right;
    end
  end

  // In a condition
  int key = 0;
  int cond_sum = 0;
  int cond_held = 0;
  if (FIRST) always @(posedge clk) key = key + 3;
  always @(posedge clk) begin
    if (key[0]) cond_sum = cond_held + 1;
    else cond_sum = cond_held;
    if (key[0]) cond_held <= cond_held + 1;
  end
  if (!FIRST) always @(posedge clk) key = key + 3;

  // As an index
  int pos = 0;
  int index_sum = 0;
  int index_held[4] = '{0, 0, 0, 0};
  if (FIRST) always @(posedge clk) pos = (pos + 3) % 4;
  always @(posedge clk) begin
    index_sum = index_held[pos] + 1;
    index_held[pos] <= index_held[pos] + 1;
  end
  if (!FIRST) always @(posedge clk) pos = (pos + 3) % 4;

  // Still split, as the block reads only what is written by nonblocking assignments, and the
  // variable it writes with a blocking one is its own
  int plain = 0;
  int own;
  int plain_a = 0;
  int plain_b = 0;
  always @(posedge clk) plain <= plain + 1;
  always @(posedge clk) begin
    own = plain + 1;
    plain_a <= own;
    plain_b <= plain + 2;
  end

  // So is this, as it is before what computes the net again, whichever of the others is first
  int net_a = 0;
  int net_b = 0;
  always @(posedge clk) begin
    net_a <= net;
    net_b <= net + 1;
  end

  int slow_b_was = 0;
  int held_was = 0;
  int back_was = 1;
  int back_a_was = 2;
  int back_c_was = 3;
  int net_held_was = 0;
  always @(negedge clk) begin
    cyc <= cyc + 1;
    // Of the values before the clock edge
    held_was <= held;
    back_was <= back;
    back_a_was <= back_a;
    back_c_was <= back_c;
    net_held_was <= net_held;
    `checkd(sum, held_was + held);
    // This block ran first, with the old 'back', or second, with the new one
    `checkd(back_c, back_a_was + 6);
    if (back_a === back_was + 4) begin
      `checkd(back, back_a_was + 96);
    end
    else begin
      `checkd(back, back_c_was + 90);
      `checkd(back_a, back + 4);
    end
    `checkd(2 * (net_sum - net_held_was), net_held);
    `checkd(last_a, last_b);
    for (int i = 0; i < 4; ++i) `checkd(each_a[i] - each_b[i], 2 * i);
    `checkd(slow_a, slow_b);
    `checkd(slow_copy, slow_b_was);
    slow_b_was <= slow_b;
    `checkd(step_seen, step - 11 + 46);
    `checkd(pair_left, pair_right);
    `checkd(cond_sum, cond_held);
    `checkd(index_held[pos] === index_sum || index_held[(pos + 1) % 4] === index_sum, 1'b1);
    `checkd(plain_a, cyc + 1);
    `checkd(plain_b, cyc + 2);
    `checkd(net_b, net_a + 1);
  end
endmodule

module t;
  logic clk = 0;
  sub #(0) sub0 (.*);
  sub #(1) sub1 (.*);
  initial begin
    repeat (20) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
