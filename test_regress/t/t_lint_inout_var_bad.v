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
    // <--- Warning: variable inout port
    inout var logic [1:0] y
);
endmodule

module sub_nonansi (
    y
);
  inout y;
  // <--- Warning: variable inout port
  logic y;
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
  // <--- Warning: variable connected
  sub u_var (.y(v));

  wire [1:0] w;
  logic [3:0] arr;
  logic [1:0] idx;
  // <--- Warning: variable connected, but not 'idx'
  sub u_sel (.y(arr[idx+:2]));
  // <--- Warning: variable connected, but not 'w'
  sub u_cat (.y({w[0], v[0]}));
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
  // <--- Warning: variable connected
  sub u_hier (.y(u_holder.hv));
  sub_ref u_ref (.y(v));

  sub_nodir u_nodir (.y(w[0]));
  sub_later u_later (
      .x(w[0]),
      .y(w[1])
  );
  sub_nodir_implicit u_nodir_implicit (.y(w[0]));
  sub_nodir_range u_nodir_range (.y(w));
  // A member of a variable
  typedef struct packed {logic [1:0] b;} mem_t;
  mem_t mem;
  // <--- Warning: variable connected
  sub u_mem (.y(mem.b));
  logic out_d;
  logic out_x;
  logic out_y;
  sub_out_var u_out_var (
      .d(out_d),
      .x(out_x),
      .y(out_y)
  );
  sub_net_types u_net_types (
      .le(),
      .be(),
      .ub(),
      .ul(),
      .pm(),
      .r(),
      .vb()
  );

  // An inout argument of a production is a variable, not a port
  int rs_count;
  initial begin
    randsequence (main)
      main : rs_inc(rs_count);
      void rs_inc(inout int n) : {n = n + 1;};
    endsequence
  end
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
    // <--- Warning
    var logic y
);
endmodule

// An inout port is a net, whose data type is 4-state (IEEE 1800-2023 6.7.1)
module sub_2state (
    // <--- Warning
    inout bit b,
    // <--- Warning
    inout int i,
    // <--- Warning
    inout bit a[2],
    inout logic l,
    input var bit iv
);
endmodule

// A port after a variable one, giving its own data type, takes its direction's default kind, a
// net, not the variable kind (IEEE 1800-2023 23.2.2.3)
module sub_later (
    // verilator lint_off NONSTD
    inout var logic x,
    // verilator lint_on NONSTD
    logic y
);
endmodule

// A variable port with no direction and an implicit type is an inout too
module sub_nodir_implicit (
    // <--- Warning
    var y
);
endmodule

module sub_nodir_range (
    // <--- Warning
    var [1:0] y
);
endmodule

typedef enum logic [1:0] {
  LE_A,
  LE_B
} le_t;
typedef enum bit [1:0] {
  BE_A,
  BE_B
} be_t;
typedef struct {bit q;} ubit_t;
typedef struct {logic q;} ulogic_t;
typedef struct packed {
  bit a;
  logic b;
} pmixed_t;

// Net data types are 4-state integral, a packed aggregate taken whole, or unpacked aggregates of
// such (IEEE 1800-2023 6.7.1)
module sub_net_types (
    inout le_t le,
    // <--- Warning
    inout be_t be,
    // <--- Warning
    inout ubit_t ub,
    inout ulogic_t ul,
    inout pmixed_t pm,
    // <--- Warning
    inout real r,
    // <--- Warning: a variable, not a net, so not of a net's data type
    inout var bit vb
);
endmodule

// An output port after a variable one, giving its own data type, keeps the variable kind
module sub_out_var (
    input logic d,
    output var logic x,
    logic y
);
  always_comb begin
    x = d;
    y = d;
  end
endmodule
