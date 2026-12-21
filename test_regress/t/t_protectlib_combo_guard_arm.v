// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A variable defined as a whole in one branch, and read only after that in the
// same branch, holds nothing from an earlier evaluation, so a library with such
// combinational logic guards its combinational update. A definition read before
// it, in another branch or outside its branch, partly written or written again,
// read in an index, public or forceable, keeps the guard off. Each real output
// keeps the caller from reusing the results. The libraries that keep state
// between evaluations (T_SELF) are only compiled.

module sub_arm (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      if (sel) q[8*idx+:8] = tmp ^ d[7:0];
      else q[8*idx+:8] = {tmp[3:0], tmp[7:4]};
    end
  end
endmodule

module ref_arm (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      if (sel) q[8*idx+:8] = tmp ^ d[7:0];
      else q[8*idx+:8] = {tmp[3:0], tmp[7:4]};
    end
  end
endmodule

module sub_na_twice (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + 1;
      q[8*idx+:8] = tmp ^ d[7:0];
      if (sel) tmp = d[15:8];
      q[31:24] = tmp;
    end
  end
endmodule

module ref_na_twice (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + 1;
      q[8*idx+:8] = tmp ^ d[7:0];
      if (sel) tmp = d[15:8];
      q[31:24] = tmp;
    end
  end
endmodule

module sub_na_part (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + 1;
      tmp[idx[2:0]] = d[75];
      q[8*idx+:8] = tmp;
    end
  end
endmodule

module ref_na_part (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + 1;
      tmp[idx[2:0]] = d[75];
      q[8*idx+:8] = tmp;
    end
  end
endmodule

module sub_na_public (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp /*verilator public_flat_rw*/;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule

module ref_na_public (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  logic [7:0] tmp /*verilator public_flat_rw*/;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule

module sub_na_force (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp /*verilator forceable*/;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule

module ref_na_force (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  logic [7:0] tmp /*verilator forceable*/;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule
`ifdef T_SELF
module sub_na_other (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      if (sel) tmp = d[7:0] + 1;
      else q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_na_before (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      q[8*idx+:8] = tmp ^ d[7:0];
      tmp = d[7:0] + 1;
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_na_self (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = tmp ^ d[7:0];
      q[8*idx+:8] = tmp + 1;
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_na_skip (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      if (sel) tmp = d[7:0] + 1;
      q[8*idx+:8] = tmp ^ d[7:0];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_na_index (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      q[tmp[3:0]*8+:8] = d[15:8];
      tmp = d[7:0] + 1;
      q[8*idx+:8] = tmp;
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_na_escape (
    input logic en,
    input logic sel,
    input logic [127:0] d,
    input logic [3:0] idx,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] tmp;
  logic [127:0] q;
  assign rout = real'(d[7:0]);
  assign o = q[31:0] ^ q[63:32] ^ q[95:64] ^ q[127:96];
  always_comb begin
    q = d;
    if (en) begin
      tmp = d[7:0] + d[15:8];
      q[8*idx+:8] = tmp ^ d[7:0];
    end
    q[23:16] = tmp;
  end
endmodule
`endif

module t (
    input clk
);
  logic en, sel;
  logic [127:0] d = '0;
  logic [3:0] idx;
  int cyc = 0;
  assign en = cyc[0];
  assign sel = cyc[1];
  assign idx = cyc[5:2];
  logic [31:0] o_arm;
  real s_arm;
  sub_arm u_arm (.en, .sel, .d, .idx, .o(o_arm), .rout(s_arm));
  logic [31:0] p_arm;
  real q_arm;
  ref_arm f_arm (.en, .sel, .d, .idx, .o(p_arm), .rout(q_arm));
  logic [31:0] o_na_twice;
  real s_na_twice;
  sub_na_twice u_na_twice (.en, .sel, .d, .idx, .o(o_na_twice), .rout(s_na_twice));
  logic [31:0] p_na_twice;
  real q_na_twice;
  ref_na_twice f_na_twice (.en, .sel, .d, .idx, .o(p_na_twice), .rout(q_na_twice));
  logic [31:0] o_na_part;
  real s_na_part;
  sub_na_part u_na_part (.en, .sel, .d, .idx, .o(o_na_part), .rout(s_na_part));
  logic [31:0] p_na_part;
  real q_na_part;
  ref_na_part f_na_part (.en, .sel, .d, .idx, .o(p_na_part), .rout(q_na_part));
  logic [31:0] o_na_public;
  real s_na_public;
  sub_na_public u_na_public (.en, .sel, .d, .idx, .o(o_na_public), .rout(s_na_public));
  logic [31:0] p_na_public;
  real q_na_public;
  ref_na_public f_na_public (.en, .sel, .d, .idx, .o(p_na_public), .rout(q_na_public));
  logic [31:0] o_na_force;
  real s_na_force;
  sub_na_force u_na_force (.en, .sel, .d, .idx, .o(o_na_force), .rout(s_na_force));
  logic [31:0] p_na_force;
  real q_na_force;
  ref_na_force f_na_force (.en, .sel, .d, .idx, .o(p_na_force), .rout(q_na_force));
`ifdef T_SELF
  logic [31:0] o_na_other;
  real s_na_other;
  sub_na_other u_na_other (.en, .sel, .d, .idx, .o(o_na_other), .rout(s_na_other));
`endif
`ifdef T_SELF
  logic [31:0] o_na_before;
  real s_na_before;
  sub_na_before u_na_before (.en, .sel, .d, .idx, .o(o_na_before), .rout(s_na_before));
`endif
`ifdef T_SELF
  logic [31:0] o_na_self;
  real s_na_self;
  sub_na_self u_na_self (.en, .sel, .d, .idx, .o(o_na_self), .rout(s_na_self));
`endif
`ifdef T_SELF
  logic [31:0] o_na_skip;
  real s_na_skip;
  sub_na_skip u_na_skip (.en, .sel, .d, .idx, .o(o_na_skip), .rout(s_na_skip));
`endif
`ifdef T_SELF
  logic [31:0] o_na_index;
  real s_na_index;
  sub_na_index u_na_index (.en, .sel, .d, .idx, .o(o_na_index), .rout(s_na_index));
`endif
`ifdef T_SELF
  logic [31:0] o_na_escape;
  real s_na_escape;
  sub_na_escape u_na_escape (.en, .sel, .d, .idx, .o(o_na_escape), .rout(s_na_escape));
`endif

  always @(posedge clk) begin
    cyc <= cyc + 1;
    d <= {d[94:0], d[127:95]} ^ {32'(cyc * 32'h9e3779b9), 96'(cyc)};
    if (cyc > 1) begin
      `checkh(o_arm, p_arm);
      `checkh(o_na_twice, p_na_twice);
      `checkh(o_na_part, p_na_part);
      `checkh(o_na_public, p_na_public);
      `checkh(o_na_force, p_na_force);
    end
    if (cyc == 90) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
