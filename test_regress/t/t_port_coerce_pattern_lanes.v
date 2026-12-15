// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each generated lane connects a pattern of a bit of an output net port and a net of the lane
// to an input port its sink drives, which drives both nets
interface lane_driver (
    output wire [1:0] p,
    input wire [1:0] value
);
  assign p = value;
endinterface
module lane_sink (
    input wire [1:0] p,
    input wire [1:0] value
);
endmodule
bind lane_sink lane_driver driver (
    .p(p),
    .value(value)
);

module lanes #(
    parameter int N
) (
    input wire [2*N-1:0] values,
    output wire [N-1:0] data,
    output wire [N-1:0] spares
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  for (genvar i = 0; i < N; ++i) begin : lane
    wire spare;
    assign spares[i] = spare;
    lane_sink sink (
        .p(ab_t'{data[i], spare}),
        .value(values[2*i+:2])
    );
  end
  // Another instance connects a value, which the sink does not drive
  lane_sink value_only (
      .p(2'b00),
      .value(2'b00)
  );
endmodule

module t;
  localparam int N = 7;
  logic [2*N-1:0] values;
  wire [N-1:0] data, spares;
  lanes #(.N(N)) lanes (
      .values(values),
      .data(data),
      .spares(spares)
  );
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  initial begin
    for (int cyc = 0; cyc < 10; ++cyc) begin
      values = crc[2*N-1:0];
      #1;
      for (int i = 0; i < N; ++i) begin
        `checkh(data[i], values[2*i+1]);
        `checkh(spares[i], values[2*i]);
      end
      crc = {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
