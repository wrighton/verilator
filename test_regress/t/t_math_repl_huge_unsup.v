// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  localparam longint N33 = 64'h1_0000_0000;
  logic [31:0] r;
  initial begin
    // Replications whose result is wider than 2**31-1 bits
    r = 32'({32'hFFFF_FFFF{1'b1}});
    r = 32'({32'h8000_0000{1'b1}});
    r = 32'({32'h4000_0000{8'h1}});
    r = 32'({N33{1'b1}});
    r = 32'({33'h1_0000_0000{1'b1}});
    r = 32'({65'h1_0000_0000_0000_0000{1'b1}});
    // Within the limit
    r = 32'({32'h10{2'b10}});
  end
endmodule
