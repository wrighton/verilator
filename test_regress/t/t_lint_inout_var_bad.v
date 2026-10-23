// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    inout wire [1:0] y
);
endmodule

module sub_var (
    inout var logic [1:0] y  // <--- Warning: variable inout port
);
endmodule

module sub_nonansi (
    y
);
  inout y;
  logic y;  // <--- Warning: variable inout port
endmodule

module sub_ref (
    ref logic [1:0] y
);
endmodule

module holder;
  logic [1:0] hv;
endmodule

module t (
    inout [1:0] io
);
  logic [1:0] v;
  sub u_var (.y(v));  // <--- Warning: variable connected

  wire [1:0] w;
  logic [3:0] arr;
  logic [1:0] idx;
  sub u_sel (.y(arr[idx+:2]));  // <--- Warning: variable connected, but not 'idx'
  sub u_cat (.y({w[0], v[0]}));  // <--- Warning: variable connected, but not 'w'
  sub u_net (.y(w));
  sub u_port (.y(io));
  sub_var u_sub_var (.y(w));
  sub_nonansi u_sub_nonansi (.y(w[0]));

  // Inout arguments and clocking signals are variables
  logic [1:0] tv;
  task automatic tsk(inout logic [1:0] x);
    x = ~x;
  endtask
  initial tsk(tv);
  clocking cb @(posedge w[0]);
    inout tv;
  endclocking
  task tsk_old;
    inout [1:0] x;
    reg [1:0] x;
    x = ~x;
  endtask
  initial tsk_old(tv);

  // A variable referenced through the hierarchy, but not on a ref port
  holder u_holder ();
  sub u_hier (.y(u_holder.hv));  // <--- Warning: variable connected
  sub_ref u_ref (.y(v));
endmodule
