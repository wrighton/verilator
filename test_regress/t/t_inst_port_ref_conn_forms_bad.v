// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A ref port connected to a net is an error however it is connected (IEEE 1800-2023 23.3.3.2)

interface ifc;
  wire w;
endinterface

module src;
  wire w;
endmodule

module sub (
    ref logic r
);
endmodule

module drv (
    output o
);
  assign o = 1'b1;
endmodule

module t_star;
  wire r;
  sub u_star (.*);  // <--- Error: net, by .*
endmodule

module t_name;
  wire r;
  sub u_name (.r);  // <--- Error: net, by .name
endmodule

module t;
  wire w;
  sub u_order (w);  // <--- Error: net, by order
  src u_src ();
  sub u_hier (.r(u_src.w));  // <--- Error: net, by hierarchical reference
  ifc u_ifc ();
  sub u_ifc_net (.r(u_ifc.w));  // <--- Error: net of an interface
  drv u_drv (.o(imp));
  sub u_implicit (.r(imp));  // <--- Error: implicit net
  t_star u_t_star ();
  t_name u_t_name ();
endmodule
