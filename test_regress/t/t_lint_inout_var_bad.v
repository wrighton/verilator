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

  sub_nodir u_nodir (.y(w[0]));
  sub_2state u_2state (
      .b(w[0]),
      .i(),
      .a(),
      .l(w[1]),
      .iv(1'b0)
  );
endmodule

// A variable port with no direction, as the first port, is an inout (IEEE 1800-2023 23.2.2.3)
module sub_nodir (
    var logic y  // <--- Warning
);
endmodule

// An inout port is a net, whose data type is 4-state (IEEE 1800-2023 6.7.1)
module sub_2state (
    inout bit b,  // <--- Warning
    inout int i,  // <--- Warning
    inout bit a[2],  // <--- Warning
    inout logic l,
    input var bit iv
);
endmodule
