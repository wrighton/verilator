// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A block that wakes another process, which then runs after all the block did before that, though
// the statements of the block have no variable in common. The other process wakes a third, so also
// runs in the 'act' region.
module t;

  logic go = 0;

  // Wakes nothing until the nonblocking assignment, so its parts may stay separate
  logic nba_e = 0;
  int nba_x = 0;
  int nba_y = 0;
  always @(nba_e) nba_y = nba_x;
  always @(posedge go) begin
    nba_x = nba_x + 60;
    nba_e <= !nba_e;
  end

  // Woken by an event, writes what the block wrote
  event ev_write;
  int ev_x = 0;
  event ev_done;
  int ev_seen = 0;
  always @(ev_done) ev_seen = ev_x;
  always @(ev_write) begin
    ev_x = ev_x + 3;
    ->ev_done;
  end
  always @(posedge go) begin
    ev_x = 10;
    ->ev_write;
  end

  // Writes what the block read before
  event ev_read;
  int read_x = 5;
  int read_y = 0;
  int read_q = 0;
  event read_done;
  int read_seen = 0;
  always @(read_done) read_seen = read_x;
  always @(ev_read) begin
    read_x = read_x + 100;
    ->read_done;
  end
  always @(posedge go) begin
    read_y = read_x;
    read_q <= read_x;
    ->ev_read;
  end

  // Under a condition
  event ev_cond;
  int cond_x = 0;
  int cond_n = 0;
  event cond_done;
  int cond_seen = 0;
  always @(cond_done) cond_seen = cond_x;
  always @(ev_cond) begin
    cond_x = cond_x + 4;
    ->cond_done;
  end
  always @(posedge go) begin
    cond_n <= cond_n + 1;
    if (cond_n[0]) begin
      cond_x = 20;
      ->ev_cond;
    end
    else cond_x = 1;
  end

  // Woken by a variable
  logic var_e = 0;
  int var_x = 0;
  int var_y = 0;
  event var_done;
  int var_seen = 0;
  always @(var_done) var_seen = var_x;
  always @(var_e) begin
    var_x = var_x + 5;
    ->var_done;
  end
  always @(posedge go) begin
    var_y = var_x;
    var_x = 30;
    var_e = !var_e;
  end

  // By a net made from a variable, among others
  logic [3:0] net_e = 0;
  wire net_clk = net_e[2] ^ net_e[0];
  int net_x = 0;
  event net_done;
  int net_seen = 0;
  always @(net_done) net_seen = net_x;
  always @(posedge net_clk or negedge net_clk) begin
    net_x = net_x + 6;
    ->net_done;
  end
  always @(posedge go) begin
    net_x = 40;
    net_e[2] = !net_e[2];
  end

  // Woken twice in one time step, the second time by the process it woke
  logic twice_a = 0;
  logic twice_b = 0;
  int twice_n = 0;
  int twice_q = 0;
  always @(posedge twice_a) twice_b = 1;
  always @(posedge go or posedge twice_b) begin
    twice_n = twice_n + 1;
    twice_q <= twice_n;
    twice_a = !twice_a;
  end

  // A process waiting in a loop
  event ev_loop;
  int loop_x = 0;
  int loop_sum = 0;
  always @(posedge go) begin
    loop_x = loop_x + 50;
    ->ev_loop;
  end
  initial forever begin
    @(ev_loop);
    loop_sum = loop_sum + loop_x;
    loop_x = loop_x + 7;
  end

  // Splits further once 'late_lt' is known to be constant, and the checks are gone
  logic late_e = 0;
  event late_done;
  logic [3:0] late_a;
  logic [3:0] late_b;
  logic late_lt;
  int late_x = 0;
  int late_y = 0;
  int late_sum = 0;
  int late_n = 0;
  always @(late_done) late_n = late_n + 1;
  always @(late_e) begin
    late_sum = late_x + late_y;
    if (late_sum != 1) ->late_done;
  end
  always @(posedge go) begin
    late_a = 4'd14;
    late_b = 4'd2;
    late_lt = $signed(late_a) < $signed(late_b);
    late_x = late_x + 10;
    if (late_lt !== 1) begin
      late_x = 3;
      $stop;
    end
    late_y = late_y + 20;
    if (late_lt !== 1) begin
      late_y = 4;
      $stop;
    end
    late_e = !late_e;
  end

`ifdef VARIABLE_DELAY
  // A delay that might be zero moves more logic to the 'act' region
  int delay = 1;
`else
  localparam int delay = 1;
`endif

  initial begin
    for (int i = 1; i <= 4; ++i) begin
      #(delay) go = 1;
      #1;
      `checkd(ev_x, 13);
      `checkd(ev_seen, 13);
      `checkd(read_x, 5 + 100 * i);
      `checkd(read_seen, 5 + 100 * i);
      `checkd(read_y, 5 + 100 * (i - 1));
      `checkd(read_q, 5 + 100 * (i - 1));
      `checkd(cond_x, (i % 2 == 0) ? 24 : 1);
      `checkd(cond_seen, (i > 1) ? 24 : 0);
      `checkd(var_x, 35);
      `checkd(var_seen, 35);
      `checkd(var_y, (i == 1) ? 0 : 35);
      `checkd(net_x, 46);
      `checkd(net_seen, 46);
      `checkd(twice_n, i + 1);
      `checkd(twice_q, i + 1);
      `checkd(loop_x, 57 * i);
      `checkd(loop_sum, 50 * i + 57 * (i * (i - 1) / 2));
      `checkd(late_sum, 30 * i);
      `checkd(late_n, i);
      `checkd(nba_x, 60 * i);
      `checkd(nba_y, 60 * i);
      go = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
