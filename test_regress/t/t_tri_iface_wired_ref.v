// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Wired nets of an interface, each driven by the interface, by a module through a reference
// on all bits, and by another module through a reference on bit 1
interface ifc_w;
  wand [2:0] wa;
  triand [2:0] ta;
  wor [2:0] wo;
  trior [2:0] to;
  logic oe = 1'b0;
  logic [2:0] ov = 3'b000;
  assign wa = oe ? ov : 3'bzzz;
  assign ta = oe ? ov : 3'bzzz;
  assign wo = oe ? ov : 3'bzzz;
  assign to = oe ? ov : 3'bzzz;
endinterface
module drv_all (
    ifc_w i,
    input logic e,
    input logic [2:0] v
);
  assign i.wa = e ? v : 3'bzzz;
  assign i.ta = e ? v : 3'bzzz;
  assign i.wo = e ? v : 3'bzzz;
  assign i.to = e ? v : 3'bzzz;
endmodule
module drv_bit (
    ifc_w i,
    input logic e,
    input logic v
);
  assign i.wa[1] = e ? v : 1'bz;
  assign i.ta[1] = e ? v : 1'bz;
  assign i.wo[1] = e ? v : 1'bz;
  assign i.to[1] = e ? v : 1'bz;
endmodule

// Wired nets of an interface driven twice through references by one module
module drv_two (
    ifc_w i,
    input logic [2:0] v1,
    input logic [2:0] v2
);
  assign i.wa = v1;
  assign i.wa = v2;
  assign i.ta = v1;
  assign i.ta = v2;
  assign i.wo = v1;
  assign i.wo = v2;
  assign i.to = v1;
  assign i.to = v2;
endmodule

// Wired nets of an interface driven only through references, by two modules always driving
interface ifc_p;
  wand wa;
  triand ta;
  wor wo;
  trior to;
endinterface
module drv_one (
    ifc_p i
);
  assign i.wa = 1'b1;
  assign i.ta = 1'b1;
  assign i.wo = 1'b1;
  assign i.to = 1'b1;
endmodule
module drv_zero (
    ifc_p i
);
  assign i.wa = 1'b0;
  assign i.ta = 1'b0;
  assign i.wo = 1'b0;
  assign i.to = 1'b0;
endmodule

// Wired nets driven through references by modules passing on the value of an input port
interface ifc_v;
  wand [1:0] wa;
  wor [1:0] wo;
endinterface
module drv_pass (
    ifc_v i,
    input logic [1:0] v
);
  assign i.wa = v;
  assign i.wo = v;
endmodule

// A tristate net of an interface driven through references, one module passing on the
// value of an input port
interface ifc_tz;
  tri [1:0] w;
endinterface
module drv_tz (
    ifc_tz i,
    input logic [1:0] v
);
  assign i.w = v;
endmodule
module drv_tz2 (
    ifc_tz i,
    input logic e
);
  assign i.w = e ? 2'b01 : 2'bzz;
endmodule

// Wired nets driven by the interface and through references
interface ifc_own;
  wand [1:0] wa;
  wor [1:0] wo;
  logic [1:0] ov = 2'b01;
  assign wa = ov;
  assign wo = ov;
endinterface
module drv_own (
    ifc_own i,
    input logic [1:0] v
);
  assign i.wa = v;
  assign i.wo = v;
endmodule
module drv_own2 (
    ifc_own i,
    input logic [1:0] v
);
  assign i.wa = v;
  assign i.wo = v;
endmodule

// A wired net driven by the interface with two strengths, and through references
interface ifc_st;
  wand [1:0] wa;
  assign wa[1] = 1'b0;
  assign (weak0, weak1) wa = 2'b11;
endinterface
module drv_st (
    ifc_st i,
    input logic [1:0] v
);
  assign i.wa = v;
endmodule
module drv_st2 (
    ifc_st i,
    input logic [1:0] v
);
  assign i.wa = v;
endmodule

// A wand net driven by a module passing on a net that may be z, and by a module driving z
interface ifc_zp;
  wand d;
endinterface
module drv_zpa (
    ifc_zp i,
    input wire x
);
  assign i.d = x;
endmodule
module drv_zpb (
    ifc_zp i,
    input wire e
);
  assign i.d = e ? 1'bz : 1'b1;
endmodule

// Wand nets driven by a module passing on an input that is z, tied to a z through a net of its
// own or to an undriven net through a concatenation, and by a module driving a value
interface ifc_zq;
  // verilator lint_off MULTIDRIVEN
  wand [1:0] d;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_zqa (
    ifc_zq i,
    input wire [1:0] p
);
  wire [1:0] w;
  assign w = p;
  assign i.d = w;
endmodule
module drv_zqb (
    ifc_zk i,
    input wire [1:0] p
);
  assign i.d = {p[0], p[1]};
endmodule
module drv_zqv (
    ifc_zq i,
    input logic [1:0] v
);
  assign i.d = v;
endmodule
interface ifc_zk;
  // verilator lint_off MULTIDRIVEN
  wand [1:0] d;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_zkv (
    ifc_zk i,
    input logic [1:0] v
);
  assign i.d = v;
endmodule

// Wand and wor nets driven through references by output ports of instances, and by modules
// driving values
interface ifc_pn;
  // verilator lint_off MULTIDRIVEN
  wand d;
  wor o;
  // verilator lint_on MULTIDRIVEN
endinterface
module pas (
    output wire o,
    input logic v
);
  assign o = v;
endmodule
module drv_pn (
    ifc_pn i,
    input logic v
);
  pas ud (
      i.d,
      v
  );
  pas uo (
      i.o,
      v
  );
endmodule
module drv_pv (
    ifc_pn i,
    input logic v
);
  assign i.d = v;
  assign i.o = v;
endmodule
module drv_pw (
    ifc_pn i,
    input logic v
);
  assign i.d = v;
  assign i.o = v;
endmodule
// A wand net driven through references by output ports of instances that may give a z
interface ifc_pz;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module paz (
    output wire o,
    input logic e,
    input logic v
);
  assign o = e ? v : 1'bz;
endmodule
module drv_pza (
    ifc_pz i,
    input logic e,
    input logic v
);
  paz u (
      i.d,
      e,
      v
  );
endmodule
module drv_pzb (
    ifc_pz i,
    input logic e,
    input logic v
);
  paz u (
      i.d,
      e,
      v
  );
endmodule

// A wand net its interface drives a bit of from an input port, and a module another bit
interface ifc_op (
    input wire v
);
  wand [1:0] d;
  assign d[1] = v;
endinterface
module drv_op (
    ifc_op i,
    input wire a
);
  assign i.d[0] = a;
endmodule

// A wand net two modules drive with one value, which another module releases
interface ifc_rl;
  // verilator lint_off MULTIDRIVEN
  wand [1:0] d;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_rl (
    ifc_rl i
);
  assign i.d = 2'b11;
endmodule
module rel_rl (
    ifc_rl i
);
  initial #1 release i.d;
endmodule

// A wand net driven weakly by its interface and strongly by a module
interface ifc_wk (
    input logic en
);
  wand d;
  assign (weak0, weak1) d = en ? 1'b0 : 1'bz;
endinterface
module drv_wk (
    ifc_wk i
);
  assign i.d = 1'b1;
endmodule

// A wired net forced through a reference
interface ifc_f;
  // verilator lint_off MULTIDRIVEN
  wand [1:0] wa;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_f (
    ifc_f i,
    input logic [1:0] v
);
  assign i.wa = v;
endmodule
module drv_f2 (
    ifc_f i,
    input logic [1:0] v
);
  assign i.wa = v;
endmodule

// An unpacked array of wired nets, elements driven by different modules
interface ifc_a;
  wand [1:0] wa[2];
endinterface
module drv_a0 (
    ifc_a i
);
  assign i.wa[0] = 2'b11;
endmodule
module drv_a1 (
    ifc_a i
);
  assign i.wa[1] = 2'b10;
endmodule

module t;
  // The value of a net anding or oring the enabled ones of the drivers, z if none is enabled
  function automatic logic [2:0] resolve(bit is_and, bit oe, logic [2:0] ov, bit ae, logic [2:0] av,
                                         bit be, logic bv);
    logic [2:0] r;
    for (int b = 0; b < 3; ++b) begin
      bit any;
      logic bit_r;
      any = oe || ae || (be && b == 1);
      bit_r = is_and;
      if (oe) bit_r = is_and ? (bit_r & ov[b]) : (bit_r | ov[b]);
      if (ae) bit_r = is_and ? (bit_r & av[b]) : (bit_r | av[b]);
      if (be && b == 1) bit_r = is_and ? (bit_r & bv) : (bit_r | bv);
      r[b] = any ? bit_r : 1'bz;
    end
    return r;
  endfunction

  // Test: drivers enabled in every combination with differing values
  logic ae = 1'b0;
  logic [2:0] av = 3'b000;
  logic be = 1'b0;
  logic bv = 1'b0;
  ifc_w u ();
  drv_all u_all (
      u,
      ae,
      av
  );
  drv_bit u_bit (
      u,
      be,
      bv
  );
  initial begin
    logic [2:0] vals[3];
    vals = '{3'b010, 3'b111, 3'b100};
    for (int oe = 0; oe < 2; ++oe) begin
      for (int ae_i = 0; ae_i < 2; ++ae_i) begin
        for (int be_i = 0; be_i < 2; ++be_i) begin
          for (int ov_i = 0; ov_i < 3; ++ov_i) begin
            for (int av_i = 0; av_i < 3; ++av_i) begin
              for (int bv_i = 0; bv_i < 2; ++bv_i) begin
                u.oe = oe[0];
                u.ov = vals[ov_i];
                ae = ae_i[0];
                av = vals[av_i];
                be = be_i[0];
                bv = bv_i[0];
                #1;
                `checkh(u.wa, resolve(1'b1, u.oe, u.ov, ae, av, be, bv));
                `checkh(u.ta, resolve(1'b1, u.oe, u.ov, ae, av, be, bv));
                `checkh(u.wo, resolve(1'b0, u.oe, u.ov, ae, av, be, bv));
                `checkh(u.to, resolve(1'b0, u.oe, u.ov, ae, av, be, bv));
              end
            end
          end
        end
      end
    end
  end

  // Test: one module driving through references twice
  logic [2:0] t_v1 = 3'b110;
  logic [2:0] t_v2 = 3'b011;
  ifc_w u_t ();
  drv_two u_two (
      u_t,
      t_v1,
      t_v2
  );
  initial begin
    #1;
    `checkh(u_t.wa, 3'b010);
    `checkh(u_t.ta, 3'b010);
    `checkh(u_t.wo, 3'b111);
    `checkh(u_t.to, 3'b111);
    t_v2 = 3'b101;
    #1;
    `checkh(u_t.wa, 3'b100);
    `checkh(u_t.wo, 3'b111);
  end

  // Test: two modules driving through references, one 1 and one 0
  ifc_p p ();
  drv_one u_one (p);
  drv_zero u_zero (p);
  initial begin
    #1;
    `checkh(p.wa, 1'b0);
    `checkh(p.ta, 1'b0);
    `checkh(p.wo, 1'b1);
    `checkh(p.to, 1'b1);
  end

  // Test: a module passing on z
  ifc_v v_z ();
  drv_pass u_vz (
      v_z,
      2'bzz
  );
  initial begin
    #1;
    `checkh(v_z.wa, 2'bzz);
    `checkh(v_z.wo, 2'bzz);
  end

  // Test: such a module passing on z, the other driving z or not
  ifc_tz tz ();
  drv_tz u_tz (
      tz,
      2'bzz
  );
  drv_tz2 u_tz2 (
      tz,
      1'b0
  );
  ifc_tz tz1 ();
  drv_tz u_tz1 (
      tz1,
      2'bzz
  );
  drv_tz2 u_tz12 (
      tz1,
      1'b1
  );
  initial begin
    #1;
    `checkh(tz.w, 2'bzz);
    `checkh(tz1.w, 2'b01);
  end

  // Test: the interface's own driver and drivers through references
  ifc_own o ();
  drv_own u_own (
      o,
      2'b10
  );
  drv_own2 u_own2 (
      o,
      2'b11
  );
  initial begin
    #1;
    `checkh(o.wa, 2'b00);
    `checkh(o.wo, 2'b11);
  end

  // Test: the strong drivers of each bit resolved, the weak driver taking no part
  logic [1:0] stv = 2'b11;
  ifc_st st ();
  drv_st u_st (
      st,
      stv
  );
  drv_st2 u_st2 (
      st,
      stv
  );
  initial begin
    #1;
    `checkh(st.wa, 2'b01);
  end

  // Test: z passed on through ports taking no part, and drivers of a released net
  ifc_zq zq ();
  wire [1:0] zq_n;
  logic [1:0] zq_v = 2'b10;
  drv_zqa u_zqa (
      zq,
      2'bzz
  );
  ifc_zk zk ();
  drv_zqb u_zqb (
      zk,
      zq_n
  );
  drv_zkv u_zkv (
      zk,
      zq_v
  );
  drv_zqv u_zqv (
      zq,
      zq_v
  );
  logic op_a = 1'b0;
  logic op_b = 1'b0;
  ifc_op op (op_b);
  drv_op u_op (
      op,
      op_a
  );
  ifc_rl rl ();
  drv_rl u_rl1 (rl);
  drv_rl u_rl2 (rl);
  rel_rl u_rl3 (rl);
  initial begin
    #2;
    `checkh(zq.d, 2'b10);
    `checkh(zk.d, 2'b10);
    `checkh(op.d, 2'b00);
    op_a = 1'b1;
    op_b = 1'b1;
    #1;
    `checkh(op.d, 2'b11);
    op_a = 1'b0;
    #1;
    `checkh(op.d, 2'b10);
    `checkh(rl.d, 2'b11);
    zq_v = 2'b01;
    #1;
    `checkh(zq.d, 2'b01);
    `checkh(zk.d, 2'b01);
  end

  // Test: output ports of instances resolved with the other drivers by the net's function
  logic pn_a = 1'b0;
  logic pn_b = 1'b1;
  logic pn_c = 1'b1;
  ifc_pn pn1 ();
  ifc_pn pn2 ();
  drv_pn u_pn1 (
      pn1,
      pn_a
  );
  drv_pv u_pv1 (
      pn1,
      pn_b
  );
  drv_pn u_pn2 (
      pn2,
      pn_a
  );
  drv_pv u_pv2 (
      pn2,
      pn_b
  );
  drv_pw u_pw2 (
      pn2,
      pn_c
  );
  initial begin
    #1;
    `checkh(pn1.d, 1'b0);
    `checkh(pn1.o, 1'b1);
    `checkh(pn2.d, 1'b0);
    `checkh(pn2.o, 1'b1);
    pn_a = 1'b1;
    pn_b = 1'b0;
    #1;
    `checkh(pn1.d, 1'b0);
    `checkh(pn1.o, 1'b1);
    pn_b = 1'b1;
    #1;
    `checkh(pn2.d, 1'b1);
    pn_a = 1'b0;
    pn_b = 1'b0;
    pn_c = 1'b0;
    #1;
    `checkh(pn2.o, 1'b0);
  end
  logic pz_ea = 1'b1;
  logic pz_eb = 1'b1;
  ifc_pz pz ();
  drv_pza u_pza (
      pz,
      pz_ea,
      1'b0
  );
  drv_pzb u_pzb (
      pz,
      pz_eb,
      1'b1
  );
  initial begin
    #1;
    `checkh(pz.d, 1'b0);
    pz_ea = 1'b0;
    #1;
    `checkh(pz.d, 1'b1);
    pz_eb = 1'b0;
    #1;
    `checkh(pz.d, 1'bz);
  end

  // Test: a z passed on through a port taking no part, and a strong driver beating a weak one
  logic zp_e = 1'b0;
  wire zp_x = zp_e ? 1'b1 : 1'bz;
  ifc_zp zp ();
  drv_zpa u_zpa (
      zp,
      zp_x
  );
  drv_zpb u_zpb (
      zp,
      zp_e
  );
  logic wk_en = 1'b0;
  ifc_wk wk (wk_en);
  drv_wk u_wk (wk);
  initial begin
    #1;
    `checkh(zp.d, 1'b1);
    `checkh(wk.d, 1'b1);
    zp_e = 1'b1;
    wk_en = 1'b1;
    #1;
    `checkh(zp.d, 1'b1);
    `checkh(wk.d, 1'b1);
  end

  // Test: a force through a reference of nets of one driver and of two
  ifc_f f1 ();
  drv_f u_f1 (
      f1,
      2'b11
  );
  ifc_f f2 ();
  drv_f u_f2 (
      f2,
      2'b11
  );
  drv_f2 u_f22 (
      f2,
      2'b10
  );
  initial begin
    #1;
    `checkh(f1.wa, 2'b11);
    force f1.wa = 2'b00;
    force f2.wa = 2'b01;
    #1;
    `checkh(f1.wa, 2'b00);
    `checkh(f2.wa, 2'b01);
    release f1.wa;
    release f2.wa;
    #1;
    `checkh(f1.wa, 2'b11);
  end

  // Test: elements of an unpacked array driven by different modules
  ifc_a a ();
  drv_a0 u_a0 (a);
  drv_a1 u_a1 (a);
  initial begin
    #1;
    `checkh(a.wa[0], 2'b11);
    `checkh(a.wa[1], 2'b10);
  end

  initial begin
    #200;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
