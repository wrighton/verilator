// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf #(
    parameter int P = 9
);
  logic [P-1:0] x;
endmodule

// Sized through an element of an instance array
module mid #(
    parameter int Q = 1
);
  leaf #(.P(6)) sub[2] ();
  logic [$bits(sub[0].x)-1:0] y;
endmodule

module t;
  mid m ();
  if ($bits(m.y) == 6) begin : g_plain
  end
  mid #(.Q(2)) mq ();
  if ($bits(mq.y) == 6) begin : g_spec
  end
endmodule
