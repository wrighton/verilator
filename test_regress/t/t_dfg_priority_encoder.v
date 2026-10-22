// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Priority encoders of 57 bits, whose generated C++ used to take exponential time to compile
module t (
    input clk
);

  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  logic [56:0] req = '0;

  // Lowest set bit
  logic [5:0] low_at;
  logic low_seen;
  always_comb begin
    low_at = 6'b0;
    low_seen = 1'b0;
    for (int i = 0; i < 57; i++) begin
      if (req[i] && !low_seen) begin
        low_at = 6'(i);
        low_seen = 1'b1;
      end
    end
  end

  // Highest set bit
  logic [5:0] high_at;
  logic high_seen;
  always_comb begin
    high_at = 6'b0;
    high_seen = 1'b0;
    for (int i = 56; i >= 0; i--) begin
      if (req[i] && !high_seen) begin
        high_at = 6'(i);
        high_seen = 1'b1;
      end
    end
  end

  // Lowest clear bit
  logic [5:0] clear_at;
  logic clear_seen;
  always_comb begin
    clear_at = 6'b0;
    clear_seen = 1'b0;
    for (int i = 0; i < 57; i++) begin
      if (!req[i] && !clear_seen) begin
        clear_at = 6'(i);
        clear_seen = 1'b1;
      end
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    case (cyc)
      0: req <= '0;
      1: req <= '1;
      2: req <= 57'd1 << 56;
      3: req <= 57'd1 << 32;
      default: req <= cyc[0] ? 57'(crc << crc[63:58]) : 57'(crc >> crc[63:58]);
    endcase
    if (cyc > 0) begin
      `checkd(low_at, req == '0 ? 6'd0 : 6'($clog2(req & -req)));
      `checkd(high_at, req == '0 ? 6'd0 : 6'($clog2({1'b0, req} + 58'd1) - 1));
      `checkd(clear_at, req == '1 ? 6'd0 : 6'($clog2(~req & -(~req))));
    end
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
