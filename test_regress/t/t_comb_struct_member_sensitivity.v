// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process that writes one member of a structure and reads another one, which another process
// writes, runs when that one changes, and is no combinational loop
module t (
    input clk
);
  localparam int WIDE = 330;
  localparam int PARTS = 90;

  int cyc = 0;
  logic [31:0] seed = 32'h1357_9bdf;
  logic [WIDE-1:0] value;
  assign value = {seed, ~seed, {(WIDE - 64) / 38{seed, 6'd9}}};

  // How many bits are set, counted bit by bit
  typedef struct packed {
    logic [8:0] ones;
    logic [WIDE-1:0] bits;
  } counted_t;
  counted_t counted;
  assign counted.bits = value;
  always_comb begin
    counted.ones = 9'd0;
    for (int i = 0; i < WIDE; ++i) begin
      if (counted.bits[i]) counted.ones = counted.ones + 9'd1;
    end
  end

  // The bits in the other order
  typedef struct packed {
    logic [WIDE-1:0] given;
    logic [WIDE-1:0] turned;
  } turned_t;
  turned_t turned;
  assign turned.given = value;
  wire [WIDE-1:0] backwards = {<<{value}};
  always @* begin
    turned.turned = '0;
    for (int i = 0; i < WIDE; ++i) turned.turned[WIDE-1-i] = turned.given[i];
  end

  // If any bit of every seventh is set; by its range alone the index might be in the other member
  typedef struct packed {
    logic [WIDE-1:0] bits;
    logic [6:0] any;
  } folded_t;
  folded_t folded;
  assign folded.bits = value & {WIDE{1'b1}} >> (seed % 270);
  always_comb begin
    folded.any = 7'd0;
    for (int i = 0; i < WIDE; ++i) folded.any[i%7] = folded.any[i%7] | folded.bits[i];
  end
  function automatic logic [6:0] any_of(logic [WIDE-1:0] bits);
    logic [WIDE+6:0] rest = {7'd0, bits};
    any_of = 7'd0;
    while (rest != 0) begin
      any_of |= rest[6:0];
      rest >>= 7;
    end
  endfunction

  // From the elements of an array, each written by a process of its own
  typedef struct packed {
    logic [15:0] total;
    logic [15:0] spare;
  } sum_t;
  sum_t sums[3];
  logic [7:0] parts[PARTS];
  for (genvar g = 0; g < PARTS; ++g) begin : gen_parts
    always_comb parts[g] = seed[7:0] + 8'(g);
  end
  assign sums[1].spare = seed[15:0];
  always_comb begin
    sums[1].total = 16'd0;
    for (int i = 0; i < PARTS; ++i) sums[1].total = sums[1].total + {8'd0, parts[i]};
    sums[1].total = sums[1].total + sums[1].spare;
  end
  function automatic logic [15:0] total_of(logic [31:0] from);
    total_of = from[15:0];
    for (int i = PARTS; i > 0; --i) total_of += 16'(8'(from[7:0] + 8'(i - 1)));
  endfunction

  // No index of the write is in the member, so it writes nothing
  typedef struct packed {
    logic [39:0] above;
    logic [23:0] low;
  } past_t;
  past_t past;
  assign past.above = {8'h5a, seed};
  always_comb begin
    past.low = 24'd0;
    past.low = past.low | past.above[30:7];
    // verilator lint_off SELRANGE
    // verilator lint_off WIDTH
    for (int i = 0; i < 40; ++i) past.low[24+i] = ~past.above[i];
    // verilator lint_on WIDTH
    // verilator lint_on SELRANGE
  end

  // Few bits, all at constant places
  struct packed {
    logic both;
    logic [1:0] of;
  } few;
  assign few.of = seed[4:3];
  always_comb begin
    few.both = 1'b1;
    few.both = few.both & few.of[0] & few.of[1];
  end

  // One element, picked when run
  typedef struct packed {
    logic [11:0] minus;
    logic [11:0] plain;
  } picked_t;
  picked_t table_q[6];
  logic [11:0] picked;
  wire [2:0] pick = 3'(seed[9:4] % 6);
  for (genvar g = 0; g < 6; ++g) begin : gen_table
    assign table_q[g].plain = seed[g+:12];
    always_comb begin
      table_q[g].minus = 12'd0;
      table_q[g].minus = table_q[g].minus - table_q[g].plain;
    end
  end
  always_comb picked = table_q[pick].minus;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    seed <= {seed[30:0], seed[31] ^ seed[21] ^ seed[1] ^ seed[0]};
    `checkh(counted.ones, 9'($countones(value)));
    `checkh(turned.turned, backwards);
    `checkh(folded.any, any_of(folded.bits));
    `checkh(sums[1].total, total_of(seed));
    `checkh(past.low, seed[30:7]);
    `checkh(past.above, {8'h5a, seed});
    `checkh(few.both, seed[4:3] == 2'd3);
    `checkh(picked, 12'(-(seed >> pick)));
    if (cyc == 50) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
