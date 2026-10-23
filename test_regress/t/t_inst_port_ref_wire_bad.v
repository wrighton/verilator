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

module sub_nansi_ref_first (
    r
);
  ref r;  // <--- Error: ref port is a net
  wire [1:0] r;
endmodule

module sub_nansi_net_first (
    r
);
  wire [1:0] r;
  ref r;  // <--- Error: ref port is a net
endmodule

module sub_nansi_tri_first (
    r
);
  tri [1:0] r;
  ref r;  // <--- Error: ref port is a net
endmodule

// Legal: a variable declared before its ref port's direction
module sub_nansi_var_first (
    r
);
  logic [1:0] r;
  ref r;
endmodule

module t;
  logic [1:0] v;
  sub u_sub (.r(v));
  logic rwv;
  sub_written u_sub_written (.rw(rwv));
  logic rtv;
  sub_tri u_sub_tri (.rt(rtv));
  logic [1:0] nrv, nnv;
  sub_nansi_ref_first u_nansi_ref_first (.r(nrv));
  sub_nansi_net_first u_nansi_net_first (.r(nnv));
  logic [1:0] ntv, nvv;
  sub_nansi_tri_first u_nansi_tri_first (.r(ntv));
  sub_nansi_var_first u_nansi_var_first (.r(nvv));
endmodule
