// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%b exp=%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// The port of the interface, that of the module, and what is below the module
`define check(sub,expv) `checkb(sub.ifc.p, expv) `checkb(sub.a, expv) `checkb(sub.leaf_i.i, expv)
// The same, for a net that is driven only if 'on'
`define check_if(sub,on,expv) if (on) begin `check(sub, expv) end else begin `check(sub, 4'bzzzz) end
// verilog_format: on

// A net and the net ports it's connected to are one net (IEEE 1800-2023 23.3.3.7), so a force of an
// interface's inout port holds for all of them until its release, after which the net has the value
// of its drivers again, and z without one (10.6.2)

// verilator lint_off ASSIGNIN

interface iface_inner (
    inout wire [3:0] p
);
  task force_ones();
    force p = 4'b1111;
  endtask
  task force_z();
    force p = 4'bzzzz;
  endtask
  task force_some_z();
    force p = 4'b1z0z;
  endtask
  task release_p();
    release p;
  endtask
endinterface

module leaf (
    input wire [3:0] i
);
endmodule

// The interface as an instance of the module, for each direction of the module's port
module sub_in (
    input wire [3:0] a
);
  iface_inner ifc (.p(a));
  leaf leaf_i (.i(a));
endmodule

module sub_inout (
    inout wire [3:0] a
);
  iface_inner ifc (.p(a));
  leaf leaf_i (.i(a));
endmodule

module sub_out (
    input wire on,
    input wire [3:0] src,
    output wire [3:0] a
);
  assign a = on ? src : 4'bzzzz;
  iface_inner ifc (.p(a));
  leaf leaf_i (.i(a));
endmodule

// The interface bound into it
module sub_bound (
    input wire [3:0] a
);
  leaf leaf_i (.i(a));
endmodule
bind sub_bound iface_inner ifc (.p(a));

module sub_bound_out (
    input wire on,
    input wire [3:0] src,
    output wire [3:0] a
);
  wire [3:0] p;
  assign a = on ? src : 4'bzzzz;
  leaf leaf_i (.i(a));
endmodule
bind sub_bound_out iface_inner ifc (.p(a));

// Connected by the same name
interface iface_named (
    inout wire [3:0] a
);
  wire [3:0] p = a;
endinterface
module sub_named (
    inout wire [3:0] a
);
  leaf leaf_i (.i(a));
endmodule
bind sub_named iface_named ifc (.*);

// Through one more interface, or one more module, on the way
interface iface_outer (
    inout wire [3:0] p
);
  iface_inner inner (.p(p));
endinterface
module sub_outer (
    inout wire [3:0] a
);
  iface_outer ifc (.p(a));
  leaf leaf_i (.i(a));
endmodule

module middle (
    inout wire [3:0] p
);
  iface_inner inner (.p(p));
endmodule
module sub_between (
    input wire [3:0] a
);
  middle ifc (.p(a));
  leaf leaf_i (.i(a));
endmodule

module t;
  logic on = 1'b1;
  logic [3:0] src = 4'b0110;

`ifndef NO_OPEN
  // Nothing above
  sub_in open_in (.a());
  sub_inout open_inout (.a());
`endif

  // A net above, always driven, or switched
  wire [3:0] n_in = src;
  wire [3:0] n_inout;
  assign n_inout = on ? src : 4'bzzzz;
  wire [3:0] n_out, n_bound_out;
  wire [3:0] n_bound = src;
  wire [3:0] n_named, n_outer, n_between;
  assign n_named = on ? src : 4'bzzzz;
  assign n_outer = on ? src : 4'bzzzz;
  assign n_between = src;
  sub_in net_in (.a(n_in));
  sub_inout net_inout (.a(n_inout));
  sub_out net_out (.on, .src, .a(n_out));
  sub_bound net_bound (.a(n_bound));
  sub_bound_out net_bound_out (.on, .src, .a(n_bound_out));
  sub_named net_named (.a(n_named));
  sub_outer net_outer (.a(n_outer));
  sub_between net_between (.a(n_between));

`ifndef NO_VALUE
  // A variable and an expression, which the module's port, a net of its own, is assigned
  logic [3:0] v_in = 4'b0110;
  sub_in var_in (.a(v_in));
  sub_in expr_in (.a(~src));
  sub_bound var_bound (.a(v_in));
`endif

  task automatic check_all();
    #1;
`ifndef NO_OPEN
    `check(open_in, 4'bzzzz)
    `check(open_inout, 4'bzzzz)
`endif
    `check(net_in, src)
    `checkb(n_in, src)
    `check_if(net_inout, on, src)
    `check_if(net_out, on, src)
    `check(net_bound, src)
    `check_if(net_bound_out, on, src)
    `check_if(net_named, on, src)
    `check_if(net_outer, on, src)
    `check(net_between, src)
`ifndef NO_VALUE
    `check(var_in, v_in)
    `check(expr_in, ~src)
    `check(var_bound, v_in)
`endif
    if (on) begin
      `checkb(n_inout, src)
      `checkb(n_out, src)
      `checkb(n_bound_out, src)
      `checkb(n_named, src)
      `checkb(n_outer, src)
    end
    else begin
      `checkb(n_inout, 4'bzzzz)
      `checkb(n_out, 4'bzzzz)
      `checkb(n_bound_out, 4'bzzzz)
      `checkb(n_named, 4'bzzzz)
      `checkb(n_outer, 4'bzzzz)
    end
  endtask

  // Each kind by itself: forced, the source changed under the force, released
  // verilog_format: off
`define FROM_IFACE(sub, ifi, net_above, force_task, expv) \
    sub.ifi.force_task(); #1; `check(sub, expv) `checkb(net_above, expv) \
    src = src + 4'd3; #1; `check(sub, expv) `checkb(net_above, expv) \
    sub.ifi.release_p(); check_all();
`define CHECK_KIND(sub, ifi, net_above) \
    check_all(); \
    `FROM_IFACE(sub, ifi, net_above, force_ones, 4'b1111) \
    `FROM_IFACE(sub, ifi, net_above, force_z, 4'bzzzz) \
    `FROM_IFACE(sub, ifi, net_above, force_some_z, 4'b1z0z) \
    force sub.ifi.p = 4'b0000; #1; `check(sub, 4'b0000) `checkb(net_above, 4'b0000) \
    on = 1'b0; src = ~src; #1; `check(sub, 4'b0000) `checkb(net_above, 4'b0000) \
    release sub.ifi.p; check_all(); \
    on = 1'b1; check_all();
  // verilog_format: on

  initial begin
    check_all();
    `CHECK_KIND(net_in, ifc, n_in)
    `CHECK_KIND(net_inout, ifc, n_inout)
    `CHECK_KIND(net_out, ifc, n_out)
    `CHECK_KIND(net_bound, ifc, n_bound)
    `CHECK_KIND(net_bound_out, ifc, n_bound_out)
    `CHECK_KIND(net_outer, ifc.inner, n_outer)
    `CHECK_KIND(net_between, ifc.inner, n_between)
`ifndef NO_OPEN
    `CHECK_KIND(open_in, ifc, open_in.a)
    `CHECK_KIND(open_inout, ifc, open_inout.a)
`endif
`ifndef NO_VALUE
    // The variable and the operands never change
    `CHECK_KIND(var_in, ifc, var_in.a)
    `CHECK_KIND(var_bound, ifc, var_bound.a)
    `CHECK_KIND(expr_in, ifc, expr_in.a)
    var_in.ifc.force_ones();
    #1 v_in = 4'b1001;
    #1;
    `check(var_in, 4'b1111)
    `check(var_bound, 4'b1001)
    `checkb(v_in, 4'b1001)
    var_in.ifc.release_p();
    check_all();
`endif
    // The connection by name
    force net_named.ifc.a = 4'b1010;
    #1;
    `check(net_named, 4'b1010)
    `checkb(n_named, 4'b1010)
    on = 1'b0;
    #1;
    `check(net_named, 4'b1010)
    release net_named.ifc.a;
    check_all();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
