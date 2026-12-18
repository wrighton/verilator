// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Compares its input port with z; the port has no tristate driver in this module
module sub (
    input [2:0] in,
    output isz,
    output is0z
);
  assign isz = in === 3'bzzz;
  assign is0z = in[0] !== 1'bz;
endmodule

// Replaces a z input with 0 (from #2117)
module compass (
    input i,
    output o
);
  assign o = (i === 1'bz) ? 1'b0 : i;
endmodule

// An inout port with no driver in this module
module pad (
    inout [2:0] io
);
endmodule

// An input port not read in this module
module lin (
    input [2:0] i
);
endmodule

// An inout port passed through nets assigned in turn to an instance's input
module chain (
    inout [2:0] io
);
  wire [2:0] f = io;
  wire [2:0] g = f;
  lin u_lin (.i(g));
endmodule

// An input passed through nets assigned in turn, and read directly too
module opfol (
    input [2:0] p
);
  wire [2:0] g = p;
  wire [2:0] g2 = g;
  lin u_f (.i(g2));
  lin u_d (.i(p));
endmodule

// Nets assigned only from each other, connected to an instance's input, which the enable does
// not follow
module loop;
  // verilator lint_off UNOPTFLAT
  wire [2:0] a;
  wire [2:0] b;
  assign a = {b[0], b[2:1]};
  assign b = a;
  // verilator lint_on UNOPTFLAT
  lin u_lin (.i(b));
endmodule

// Passes its inout port through a net to an input compared with z through a hierarchical
// reference
module bit_leaf (
    input p
);
endmodule

module bit_hop (
    inout src
);
  wire first = src;
  bit_leaf leaf (first);
endmodule

module t (
    input clk
);

  int cyc = 0;
  wire [2:0] v = cyc[2:0];
  wire en = cyc[1];
  wire [2:0] w;
  assign w = en ? v : 3'bz;

  wire var_z, var_0z;
  sub u_var (.in(v), .isz(var_z), .is0z(var_0z));
  wire tri_z, tri_0z;
  sub u_tri (.in(w), .isz(tri_z), .is0z(tri_0z));
  wire expr_z, expr_0z;
  sub u_expr (.in(v + 3'd1), .isz(expr_z), .is0z(expr_0z));
  wire uc_z, uc_0z;
  sub u_uc (.in(), .isz(uc_z), .is0z(uc_0z));
  wire cmp_v, cmp_w;
  compass u_cmp_v (.i(v[0]), .o(cmp_v));
  compass u_cmp_w (.i(w[0]), .o(cmp_w));
  pad u_pad (.io(w));
  pad u_pad_v (.io(v));
  lin u_lin (.i(v));
  // Driven on one bit only, so floating on the others
  wire [2:0] fl;
  assign fl[2] = 1'b1;
  lin u_lin_fl (.i(fl));
  chain u_chain (.io(w));
  // Pulled after the instance, so never z
  wire [2:0] pw;
  assign pw = en ? v : 3'bz;
  chain u_pulled (.io(pw));
  pullup (pw[2]);
  pulldown (pw[1]);
  pulldown (pw[0]);
  // An operator gives x, never z, for z operands
  wire [2:0] wn;
  assign wn = en ? ~v : 3'bz;
  opfol u_opfol (.p(w | wn));
  opfol u_opmul (.p(w * wn));
  // A shift passes z bits: driven for the nets following the port, as before, whatever the
  // port's direct reads take
  opfol u_opshl (.p(w << 1));
  loop u_loop ();

  // Compared from another module, a port has the drive state of its connection
  bit pad_bit_z;
  task check_pad_bit;
    pad_bit_z = u_pad.io[0] === 1'bz;
  endtask
  function automatic int pad_case();
    // verilator lint_off CASEWITHX
    case (u_pad.io)
      3'bzzz: return 1;
      default: return 2;
    endcase
    // verilator lint_on CASEWITHX
  endfunction

  // Instances on single bits of a net
  wire [1:0] b = en ? v[1:0] : 2'bzz;
  bit_hop u_b0 (b[0]);
  bit_hop u_b1 (b[1]);
  bit_hop u_ba[1:0] (b);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    `checkh(var_z, 1'b0);
    `checkh(var_0z, 1'b1);
    `checkh(tri_z, !en);
    `checkh(tri_0z, en);
    `checkh(expr_z, 1'b0);
    `checkh(expr_0z, 1'b1);
    `checkh(uc_z, 1'b1);
    `checkh(uc_0z, 1'b0);
    `checkh(cmp_v, v[0]);
    `checkh(cmp_w, en & v[0]);
    `checkh(u_var.in === 3'bzzz, 1'b0);
    `checkh(u_var.in[0] !== 1'bz, 1'b1);
    `checkh(u_tri.in === 3'bzzz, !en);
    `checkh(u_tri.in[0] === 1'bz, !en);
    `checkh(u_expr.in === 3'bzzz, 1'b0);
    `checkh(u_pad.io === 3'bzzz, !en);
    `checkh(u_pad_v.io[1] === 1'bz, 1'b0);
    `checkh(u_lin.i === 3'bzzz, 1'b0);
    `checkh(u_lin.i[0] === 1'bz, 1'b0);
    `checkh(u_chain.u_lin.i === 3'bzzz, !en);
    `checkh(u_chain.u_lin.i[0] === 1'bz, !en);
    `checkh(u_opfol.u_f.i === 3'bzzz, 1'b0);
    `checkh(u_opfol.u_d.i[0] === 1'bz, 1'b0);
    `checkh(u_opmul.u_f.i === 3'bzzz, 1'b0);
    `checkh(u_opmul.u_d.i === 3'bzzz, 1'b0);
    `checkh(u_opshl.u_f.i === 3'bzzz, 1'b0);
    `checkh(u_pulled.u_lin.i[0] === 1'bz, 1'b0);
    `checkh(u_pulled.u_lin.i[2] === 1'bz, 1'b0);
    check_pad_bit();
    `checkh(pad_bit_z, !en);
    `checkh(pad_case(), en ? 2 : 1);
    `checkh(u_lin_fl.i === 3'b1zz, 1'b1);
    `checkh({u_b1.leaf.p === 1'bz, u_b0.leaf.p === 1'bz}, {!en, !en});
    `checkh({u_ba[1].leaf.p === 1'bz, u_ba[0].leaf.p === 1'bz}, {!en, !en});
    if (en) `checkh({u_b1.leaf.p, u_b0.leaf.p, u_ba[1].leaf.p, u_ba[0].leaf.p}, {v[1:0], v[1:0]});
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
