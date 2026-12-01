// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;

  logic [7:0] a;
  logic [15:0] b;
  byte q8[$];
  int n;

  // Streams of a dynamically sized operand, and a '<<' stream from an output
  sub_q u_q (.p({>>{q8}}), .n(n));
  sub_dyn u_dyn (.p({<<8{q8, a}}));
  sub_out u_out (.p({<<8{a, b}}));

endmodule

typedef byte bq_t[$];

module sub_q (
    input bq_t p,
    output int n
);
  assign n = p.size();
endmodule

module sub_dyn (
    input byte p[]
);
endmodule

module sub_out (
    output byte p[$]
);
endmodule
