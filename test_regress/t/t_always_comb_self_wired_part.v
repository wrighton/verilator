// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// As t_always_comb_self_wired, with ports of several parts, which the always_comb writes before
// and after reading others by the name of its input port

typedef struct packed {
  logic [7:0] high;
  logic [7:0] low;
} pair_t;

typedef struct {
  logic [7:0] first;
  logic [7:0] second;
} pair_unpacked_t;

module unpacked (
    input logic [7:0] data,
    input logic [7:0] back[2],
    output logic [7:0] driven[2],
    output logic [7:0] result
);
  always_comb begin
    driven[0] = data;
    result = back[1];
    driven[1] = data + 8'd1;
  end
endmodule

// Written only after the read
module unpacked_after (
    input logic [7:0] data,
    input logic [7:0] back[2],
    output logic [7:0] driven[2],
    output logic [7:0] result
);
  always_comb begin
    result = back[0];
    driven[0] = data;
    driven[1] = 8'd3;
  end
endmodule

// Each part from the one before, last first
module chain (
    input logic [7:0] data,
    input logic [3:0][7:0] back,
    output logic [3:0][7:0] driven,
    output logic [7:0] result
);
  always_comb begin
    driven[0] = data;
    result = back[3];
    driven[3] = back[2] + 8'd1;
    driven[2] = back[1] + 8'd1;
    driven[1] = back[0] + 8'd1;
  end
endmodule

module packed_struct (
    input logic [7:0] data,
    input pair_t back,
    output pair_t driven,
    output logic [7:0] result
);
  always_comb begin
    driven.low = data;
    result = back.high;
    driven.high = data + 8'd1;
  end
endmodule

module unpacked_struct (
    input logic [7:0] data,
    input pair_unpacked_t back,
    output pair_unpacked_t driven,
    output logic [7:0] result
);
  always_comb begin
    driven.first = data;
    result = back.second;
    driven.second = data + 8'd1;
  end
endmodule

module split (
    input logic [7:0] data,
    input logic [15:0] back,
    output logic [15:0] driven  /* verilator split_var */,
    output logic [7:0] result
);
  always_comb begin
    driven[3:0] = data[3:0];
    result = back[15:8];
    driven[7:4] = data[7:4];
    driven[15:8] = data + 8'd1;
  end
endmodule

// A read in a loop, before and after the writes of the same loop
module in_loop (
    input logic [7:0] data,
    input logic [7:0] back[4],
    output logic [7:0] driven[4],
    output logic [7:0] result
);
  always_comb begin
    result = 8'd0;
    /* verilator unroll_disable */
    for (int i = 0; i < 4; ++i) begin
      driven[i] = data + 8'(i);
      result ^= back[3-i];
    end
  end
endmodule

// Written again after a read by the name of the input
module again (
    input logic [7:0] data,
    input logic [1:0][7:0] back,
    output logic [1:0][7:0] driven,
    output logic [7:0] result
);
  always_comb begin
    driven[0] = data;
    result = back[1] + back[0];
    driven = {2{data}};
  end
endmodule

module t;
  logic [7:0] data = 0;

  wire [7:0] net_unpacked[2];
  wire [7:0] res_unpacked;
  unpacked u_unpacked (
      .data(data),
      .back(net_unpacked),
      .driven(net_unpacked),
      .result(res_unpacked)
  );

  logic [7:0] var_after[2];
  wire [7:0] res_after;
  unpacked_after u_after (
      .data(data),
      .back(var_after),
      .driven(var_after),
      .result(res_after)
  );

  wire [3:0][7:0] net_chain;
  wire [7:0] res_chain;
  chain u_chain (
      .data(data),
      .back(net_chain),
      .driven(net_chain),
      .result(res_chain)
  );

  pair_t var_packed_struct;
  wire [7:0] res_packed_struct;
  packed_struct u_packed_struct (
      .data(data),
      .back(var_packed_struct),
      .driven(var_packed_struct),
      .result(res_packed_struct)
  );

  pair_unpacked_t var_unpacked_struct;
  wire [7:0] res_unpacked_struct;
  unpacked_struct u_unpacked_struct (
      .data(data),
      .back(var_unpacked_struct),
      .driven(var_unpacked_struct),
      .result(res_unpacked_struct)
  );

  wire [15:0] net_split;
  wire [7:0] res_split;
  split u_split (
      .data(data),
      .back(net_split),
      .driven(net_split),
      .result(res_split)
  );

  logic [7:0] var_loop[4];
  wire [7:0] res_loop;
  in_loop u_loop (
      .data(data),
      .back(var_loop),
      .driven(var_loop),
      .result(res_loop)
  );

  wire [1:0][7:0] net_again;
  wire [7:0] res_again;
  again u_again (
      .data(data),
      .back(net_again),
      .driven(net_again),
      .result(res_again)
  );

  initial begin
    for (int i = 1; i < 20; ++i) begin
      #1;
      data = 8'(i * 37);
      #1;
      `checkh(res_unpacked, data + 8'd1);
      `checkh(res_after, data);
      `checkh(res_chain, data + 8'd3);
      `checkh(res_packed_struct, data + 8'd1);
      `checkh(res_unpacked_struct, data + 8'd1);
      `checkh(res_split, data + 8'd1);
      `checkh(res_loop, data ^ (data + 8'd1) ^ (data + 8'd2) ^ (data + 8'd3));
      `checkh(res_again, data + data);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
