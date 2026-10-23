// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    ref wire [1:0] r  // <--- Error: ref port is a net
);
endmodule

module sub_written (
    ref wire rw  // <--- Error: ref port is a net
);
  initial rw = '0;
endmodule

module sub_tri (
    ref tri rt  // <--- Error: ref port is a net
);
endmodule

module t;
  logic [1:0] v;
  sub u_sub (.r(v));
  logic rwv;
  sub_written u_sub_written (.rw(rwv));
  logic rtv;
  sub_tri u_sub_tri (.rt(rtv));
endmodule
