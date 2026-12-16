// DESCRIPTION: Verilator: Interface tristate net driven by several instances through ports
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each instance driving a net through an interface port is a separate driver; a driven
// value wins over z, and an undriven tri net is z, or 1 for tri1 (IEEE 1800-2023 6.6.1, 6.6.5)

interface ifc8;
  tri [7:0] d;
endinterface

module drv8 (
    ifc8 i,
    input logic en,
    input logic [7:0] v
);
  assign i.d = en ? v : 8'bz;
endmodule

interface ifc33;
  tri [32:0] d;
  modport drv_mp(inout d);
endinterface

module drv33 (
    ifc33.drv_mp i,
    input logic en,
    input logic [32:0] v
);
  assign i.d = en ? v : 33'bz;
endmodule

interface ifc1;
  tri d;
  modport drv_mp(inout d);
endinterface

module drv1_mp (
    ifc1.drv_mp i,
    input logic en,
    input logic v
);
  assign i.d = en ? v : 1'bz;
endmodule

module drv1 (
    ifc1 i,
    input logic en,
    input logic v
);
  assign i.d = en ? v : 1'bz;
endmodule

interface ifc_pull;
  tri1 [7:1] d;
endinterface

module drv_pull (
    ifc_pull i,
    input logic en,
    input logic [7:1] v
);
  assign i.d = en ? v : 7'bz;
endmodule

module wrap8 (
    ifc8 j,
    input logic en,
    input logic [7:0] v
);
  drv8 u (
      .i(j),
      .en(en),
      .v(v)
  );
endmodule

interface ifc_outer;
  ifc8 sub ();
endinterface

module drv_nested (
    ifc_outer o,
    input logic en,
    input logic [7:0] v
);
  assign o.sub.d = en ? v : 8'bz;
endmodule

module drv_up (
    input logic en,
    input logic [7:0] v
);
  assign t.i_up.d = en ? v : 8'bz;
endmodule

module t;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  int cyc = 0;
  // Which driver is enabled: one at a time, then none
  function automatic logic [2:0] oneHot(int n);
    return (cyc % (n + 1)) == n ? 3'b0 : 3'b1 << (cyc % (n + 1));
  endfunction

  // Two instances of one module through plain interface ports
  ifc8 i_two ();
  logic [1:0] two_en;
  drv8 u_two0 (
      .i(i_two),
      .en(two_en[0]),
      .v(crc[7:0])
  );
  drv8 u_two1 (
      .i(i_two),
      .en(two_en[1]),
      .v(crc[15:8])
  );

  // Three instances through a modport with inout
  ifc33 i_three ();
  logic [2:0] three_en;
  for (genvar g = 0; g < 3; ++g) begin : gen_three
    drv33 u (
        .i(i_three),
        .en(three_en[g]),
        .v(crc[g*7+:33])
    );
  end

  // Two instances through a modport, one through a plain interface port
  ifc1 i_mix ();
  logic [2:0] mix_en;
  drv1_mp u_mix_mp0 (
      .i(i_mix),
      .en(mix_en[0]),
      .v(crc[0])
  );
  drv1_mp u_mix_mp1 (
      .i(i_mix),
      .en(mix_en[1]),
      .v(crc[1])
  );
  drv1 u_mix_plain (
      .en(mix_en[2]),
      .v(crc[2]),
      .i(i_mix)
  );

  // tri1 net
  ifc_pull i_pull ();
  logic [1:0] pull_en;
  drv_pull u_pull0 (
      .i(i_pull),
      .en(pull_en[0]),
      .v(crc[6:0])
  );
  drv_pull u_pull1 (
      .i(i_pull),
      .en(pull_en[1]),
      .v(crc[13:7])
  );

  // Instances under two instances of a module passing its interface port down
  ifc8 i_wrap ();
  logic [1:0] wrap_en;
  wrap8 u_wrap0 (
      .j(i_wrap),
      .en(wrap_en[0]),
      .v(crc[23:16])
  );
  wrap8 u_wrap1 (
      .j(i_wrap),
      .en(wrap_en[1]),
      .v(crc[31:24])
  );

  // Net of an interface nested in an interface reached through a port
  ifc_outer i_outer ();
  logic [1:0] nested_en;
  drv_nested u_nested0 (
      .o(i_outer),
      .en(nested_en[0]),
      .v(crc[39:32])
  );
  drv_nested u_nested1 (
      .o(i_outer),
      .en(nested_en[1]),
      .v(crc[47:40])
  );

  // Two instances driving by an upward hierarchical name
  ifc8 i_up ();
  logic [1:0] up_en;
  drv_up u_up0 (
      .en(up_en[0]),
      .v(crc[55:48])
  );
  drv_up u_up1 (
      .en(up_en[1]),
      .v(crc[63:56])
  );

  initial begin
    repeat (30) begin
      two_en = 2'(oneHot(2));
      three_en = oneHot(3);
      mix_en = oneHot(3);
      pull_en = 2'(oneHot(2));
      wrap_en = 2'(oneHot(2));
      nested_en = 2'(oneHot(2));
      up_en = 2'(oneHot(2));
      #1;
      `checkh(i_two.d === 8'bz, two_en == 0);
      if (two_en != 0) `checkh(i_two.d, two_en[0] ? crc[7:0] : crc[15:8]);
      `checkh(i_three.d === 33'bz, three_en == 0);
      if (three_en != 0)
        `checkh(i_three.d, three_en[0] ? crc[32:0] : three_en[1] ? crc[39:7] : crc[46:14]);
      `checkh(i_mix.d === 1'bz, mix_en == 0);
      if (mix_en != 0) `checkh(i_mix.d, mix_en[0] ? crc[0] : mix_en[1] ? crc[1] : crc[2]);
      `checkh(i_pull.d, pull_en[0] ? crc[6:0] : pull_en[1] ? crc[13:7] : 7'h7f);
      `checkh(i_wrap.d === 8'bz, wrap_en == 0);
      if (wrap_en != 0) `checkh(i_wrap.d, wrap_en[0] ? crc[23:16] : crc[31:24]);
      `checkh(i_outer.sub.d === 8'bz, nested_en == 0);
      if (nested_en != 0) `checkh(i_outer.sub.d, nested_en[0] ? crc[39:32] : crc[47:40]);
      `checkh(i_up.d === 8'bz, up_en == 0);
      if (up_en != 0) `checkh(i_up.d, up_en[0] ? crc[55:48] : crc[63:56]);
      crc = {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
      ++cyc;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
