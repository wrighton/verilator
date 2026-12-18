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
module drv_pass2 (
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

  // Test: a module passing on z alone, and with another module's value
  ifc_v v_z ();
  drv_pass u_vz (
      v_z,
      2'bzz
  );
  ifc_v v_zb ();
  drv_pass u_vzb (
      v_zb,
      2'bzz
  );
  drv_pass2 u_vzb2 (
      v_zb,
      2'b10
  );
  initial begin
    #1;
    `checkh(v_z.wa, 2'bzz);
    `checkh(v_z.wo, 2'bzz);
    `checkh(v_zb.wa, 2'b10);
    `checkh(v_zb.wo, 2'b10);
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
