// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package hier_param_pkg;
  localparam byte PL = 8'hff;
  localparam real PR = 2.5;
endpackage

module t;
  // The untyped parameter is 32 bits wide for 5, but 8 bits for 8'd5, also relative to the
  // default value
  int width_5, width_8d5, width_8d0;
  longint value_5, value_8d5, value_8d0;
  mid #(.P(5)) m_5 (
      .width(width_5),
      .value(value_5)
  );
  mid #(.P(8'd5)) m_8d5 (
      .width(width_8d5),
      .value(value_8d5)
  );
  mid #(.P(8'd0)) m_8d0 (
      .width(width_8d0),
      .value(value_8d0)
  );
  initial begin
    #1;
    `checkd(width_5, 32);
    `checkd(value_5, 5);
    `checkd(width_8d5, 8);
    `checkd(value_8d5, 5);
    `checkd(width_8d0, 8);
    `checkd(value_8d0, 0);
  end

  // Signedness differs likewise
  bit sgn_8sd5, sgn_8d5b, sgn_32d5;
  mid_sgn #(.P(8'sd5)) m_8sd5 (.sgn(sgn_8sd5));
  mid_sgn #(.P(8'd5)) m_8d5b (.sgn(sgn_8d5b));
  mid_sgn #(.P(32'd5)) m_32d5 (.sgn(sgn_32d5));
  initial begin
    #1;
    `checkd(sgn_8sd5, 1'b1);
    `checkd(sgn_8d5b, 1'b0);
    `checkd(sgn_32d5, 1'b0);
  end

  // An unbased unsized value is 1 bit wide, as is 1'b1
  int width_ones, width_1b1;
  longint value_ones, value_1b1;
  mid #(.P('1)) m_ones (
      .width(width_ones),
      .value(value_ones)
  );
  mid #(.P(1'b1)) m_1b1 (
      .width(width_1b1),
      .value(value_1b1)
  );
  initial begin
    #1;
    `checkd(width_ones, 1);
    `checkd(value_ones, 1);
    `checkd(width_1b1, 1);
    `checkd(value_1b1, 1);
  end

  // An integral value for a real default, and a real value for an integral default
  int width_int, width_real;
  longint value_int, value_real;
  mid_real #(.P(1)) m_int (
      .width(width_int),
      .value(value_int)
  );
  mid #(.P(2.5)) m_real (
      .width(width_real),
      .value(value_real)
  );
  initial begin
    #1;
    `checkd(width_int, 32);
    `checkd(value_int, 1);
    `checkd(width_real, 64);
    `checkd(value_real, 3);
  end

  // A value relative to a default value that is an expression
  int width_q;
  longint value_q;
  mid_q #(.Q(4'd9)) m_q (
      .width(width_q),
      .value(value_q)
  );
  initial begin
    #1;
    `checkd(width_q, 4);
    `checkd(value_q, 9);
  end

  // A comparison is 1 bit wide, both when equal and when not equal to the default value
  int width_real_mode, width_bypass;
  longint value_real_mode, value_bypass;
  wrap #(.MODE("REAL")) w_real (
      .width(width_real_mode),
      .value(value_real_mode)
  );
  wrap #(.MODE("BYPASS")) w_bypass (
      .width(width_bypass),
      .value(value_bypass)
  );
  initial begin
    #1;
    `checkd(width_real_mode, 1);
    `checkd(value_real_mode, 0);
    `checkd(width_bypass, 1);
    `checkd(value_bypass, 1);
  end

  // A real value is that of its bits, so -0.0 is not 0.0, in either order
  logic [63:0] bits_pz, bits_nz, bits_nz2, bits_pz2, bits_r1_pz, bits_r1_nz, bits_25, bits_25e;
  mid_bits #(.P(0.0)) m_pz (.bits(bits_pz));
  mid_bits #(.P(-0.0)) m_nz (.bits(bits_nz));
  mid_bits2 #(.P(-0.0)) m_nz2 (.bits(bits_nz2));
  mid_bits2 #(.P(0.0)) m_pz2 (.bits(bits_pz2));
  mid_bits_real #(.P(0.0)) m_r1_pz (.bits(bits_r1_pz));
  mid_bits_real #(.P(-0.0)) m_r1_nz (.bits(bits_r1_nz));
  mid_bits #(.P(2.5)) m_25 (.bits(bits_25));
  mid_bits #(.P(2.5000000000000004)) m_25e (.bits(bits_25e));
  initial begin
    #1;
    `checkh(bits_pz, 64'h0000_0000_0000_0000);
    `checkh(bits_nz, 64'h8000_0000_0000_0000);
    `checkh(bits_nz2, 64'h8000_0000_0000_0000);
    `checkh(bits_pz2, 64'h0000_0000_0000_0000);
    `checkh(bits_r1_pz, 64'h0000_0000_0000_0000);
    `checkh(bits_r1_nz, 64'h8000_0000_0000_0000);
    `checkh(bits_25, 64'h4004_0000_0000_0000);
    `checkh(bits_25e, 64'h4004_0000_0000_0001);
  end

  // A parameter declared with a signing has it, whatever that of its value, and equal values
  // of the type it gives share a library
  int width_sd, width_s7d5, width_s7sd5;
  longint value_sd, value_s7d5, value_s7sd5;
  bit sgn_sd, sgn_s7d5, sgn_s7sd5;
  mid_signed m_sd (
      .width(width_sd),
      .value(value_sd),
      .sgn(sgn_sd)
  );
  mid_signed #(
      .P(7'd5)
  ) m_s7d5 (
      .width(width_s7d5),
      .value(value_s7d5),
      .sgn(sgn_s7d5)
  );
  mid_signed #(
      .P(7'sd5)
  ) m_s7sd5 (
      .width(width_s7sd5),
      .value(value_s7sd5),
      .sgn(sgn_s7sd5)
  );
  int width_s8d6, width_s8sd6;
  longint value_s8d6, value_s8sd6;
  bit sgn_s8d6, sgn_s8sd6;
  mid_signed #(
      .P(8'd6)
  ) m_s8d6 (
      .width(width_s8d6),
      .value(value_s8d6),
      .sgn(sgn_s8d6)
  );
  mid_signed #(
      .P(8'sd6)
  ) m_s8sd6 (
      .width(width_s8sd6),
      .value(value_s8sd6),
      .sgn(sgn_s8sd6)
  );
  initial begin
    #1;
    `checkd(width_sd, 7);
    `checkd(value_sd, 5);
    `checkd(sgn_sd, 1'b1);
    `checkd(width_s7d5, 7);
    `checkd(value_s7d5, 5);
    `checkd(sgn_s7d5, 1'b1);
    `checkd(width_s7sd5, 7);
    `checkd(value_s7sd5, 5);
    `checkd(sgn_s7sd5, 1'b1);
    `checkd(width_s8d6, 8);
    `checkd(value_s8d6, 6);
    `checkd(sgn_s8d6, 1'b1);
    `checkd(width_s8sd6, 8);
    `checkd(value_s8sd6, 6);
    `checkd(sgn_s8sd6, 1'b1);
  end

  // A typed parameter is given its own type, so equal values of other types share a library
  int width_t5, width_t32d5, width_tud5;
  longint value_t5, value_t32d5, value_tud5;
  mid_typed #(
      .P(5)
  ) m_t5 (
      .width(width_t5),
      .value(value_t5)
  );
  mid_typed #(
      .P(32'd5)
  ) m_t32d5 (
      .width(width_t32d5),
      .value(value_t32d5)
  );
  mid_typed #(
      .P('d5)
  ) m_tud5 (
      .width(width_tud5),
      .value(value_tud5)
  );
  localparam logic [15:0] L5 = 5;
  int width_t16d5, width_tl5, width_t46, width_t04, width_tm1, width_tff;
  longint value_t16d5, value_tl5, value_t46, value_t04, value_tm1, value_tff;
  mid_typed #(
      .P(16'd5)
  ) m_t16d5 (
      .width(width_t16d5),
      .value(value_t16d5)
  );
  mid_typed #(
      .P(L5)
  ) m_tl5 (
      .width(width_tl5),
      .value(value_tl5)
  );
  // verilator lint_off REALCVT
  mid_typed #(
      .P(4.6)
  ) m_t46 (
      .width(width_t46),
      .value(value_t46)
  );
  // The default as of its type
  mid_typed #(
      .P(0.4)
  ) m_t04 (
      .width(width_t04),
      .value(value_t04)
  );
  // verilator lint_on REALCVT
  mid_typed #(
      .P(-1)
  ) m_tm1 (
      .width(width_tm1),
      .value(value_tm1)
  );
  mid_typed #(
      .P(32'hffff_ffff)
  ) m_tff (
      .width(width_tff),
      .value(value_tff)
  );
  initial begin
    #1;
    `checkd(width_t5, 32);
    `checkd(value_t5, 5);
    `checkd(width_t32d5, 32);
    `checkd(value_t32d5, 5);
    `checkd(width_tud5, 32);
    `checkd(value_tud5, 5);
    `checkd(width_t16d5, 32);
    `checkd(value_t16d5, 5);
    `checkd(width_tl5, 32);
    `checkd(value_tl5, 5);
    `checkd(width_t46, 32);
    `checkd(value_t46, 5);
    `checkd(width_t04, 32);
    `checkd(value_t04, 0);
    `checkd(width_tm1, 32);
    `checkd(value_tm1, -1);
    `checkd(width_tff, 32);
    `checkd(value_tff, -1);
  end

  // A value equal to the default, given before or without an instance of the default
  int width_so, width_uo, width_ud;
  longint value_so, value_uo, value_ud;
  bit sgn_so, sgn_uo, sgn_ud;
  mid_sgnonly #(
      .P(8'sd5)
  ) m_so (
      .width(width_so),
      .value(value_so),
      .sgn(sgn_so)
  );
  mid_unsigned #(
      .P(8'd5)
  ) m_uo (
      .width(width_uo),
      .value(value_uo),
      .sgn(sgn_uo)
  );
  mid_unsigned m_ud (
      .width(width_ud),
      .value(value_ud),
      .sgn(sgn_ud)
  );
  initial begin
    #1;
    `checkd(width_so, 8);
    `checkd(value_so, 5);
    `checkd(sgn_so, 1'b1);
    `checkd(width_uo, 8);
    `checkd(value_uo, 5);
    `checkd(sgn_uo, 1'b0);
    `checkd(width_ud, 8);
    `checkd(value_ud, 5);
    `checkd(sgn_ud, 1'b0);
  end

  // -0.0 is not a default of 0.0, given before an instance of the default
  logic [63:0] bits_rz_nz, bits_rz_d, bits_uz_nz, bits_uz_d;
  mid_bits_rzero #(.P(-0.0)) m_rz_nz (.bits(bits_rz_nz));
  mid_bits_rzero m_rz_d (.bits(bits_rz_d));
  mid_bits_uzero #(.P(-0.0)) m_uz_nz (.bits(bits_uz_nz));
  mid_bits_uzero m_uz_d (.bits(bits_uz_d));
  initial begin
    #1;
    `checkh(bits_rz_nz, 64'h8000_0000_0000_0000);
    `checkh(bits_rz_d, 64'h0000_0000_0000_0000);
    `checkh(bits_uz_nz, 64'h8000_0000_0000_0000);
    `checkh(bits_uz_d, 64'h0000_0000_0000_0000);
  end

  // Integral values of the same bits but another sign are other reals, in either order
  logic [63:0] bits_u254, bits_sfe, bits_sfe2, bits_u2542;
  mid_bits_r15 #(.P(8'd254)) m_u254 (.bits(bits_u254));
  mid_bits_r15 #(.P(8'shfe)) m_sfe (.bits(bits_sfe));
  mid_bits_r15b #(.P(8'shfe)) m_sfe2 (.bits(bits_sfe2));
  mid_bits_r15b #(.P(8'd254)) m_u2542 (.bits(bits_u2542));
  initial begin
    #1;
    `checkh(bits_u254, 64'h406f_c000_0000_0000);
    `checkh(bits_sfe, 64'hc000_0000_0000_0000);
    `checkh(bits_sfe2, 64'hc000_0000_0000_0000);
    `checkh(bits_u2542, 64'h406f_c000_0000_0000);
  end

  // Of the other signing first, then of the default's, with no instance of the default
  int width_so2;
  longint value_so2;
  bit sgn_so2;
  mid_sgnonly #(
      .P(8'd5)
  ) m_so2 (
      .width(width_so2),
      .value(value_so2),
      .sgn(sgn_so2)
  );
  initial begin
    #1;
    `checkd(width_so2, 8);
    `checkd(value_so2, 5);
    `checkd(sgn_so2, 1'b1);
  end

  // A parameter declared with a signing still takes the width of its value
  int width_w8, width_w16;
  longint value_w8, value_w16;
  bit sgn_w8, sgn_w16;
  mid_sgnwidth #(
      .P(8'd5)
  ) m_w8 (
      .width(width_w8),
      .value(value_w8),
      .sgn(sgn_w8)
  );
  mid_sgnwidth #(
      .P(16'd5)
  ) m_w16 (
      .width(width_w16),
      .value(value_w16),
      .sgn(sgn_w16)
  );
  initial begin
    #1;
    `checkd(width_w8, 8);
    `checkd(value_w8, 5);
    `checkd(sgn_w8, 1'b1);
    `checkd(width_w16, 16);
    `checkd(value_w16, 5);
    `checkd(sgn_w16, 1'b1);
  end

  // A typed parameter is given values of other types as of its type, sharing a library
  int width_b8, width_b5, width_b16;
  longint value_b8, value_b5, value_b16;
  mid_byte #(
      .P(8'd5)
  ) m_b8 (
      .width(width_b8),
      .value(value_b8)
  );
  mid_byte #(
      .P(5)
  ) m_b5 (
      .width(width_b5),
      .value(value_b5)
  );
  mid_byte #(
      .P(8'sd5)
  ) m_b16 (
      .width(width_b16),
      .value(value_b16)
  );
  // Of any width
  int width_b3, width_b12, width_b16s;
  longint value_b3, value_b12, value_b16s;
  mid_byte #(
      .P(4'(5))
  ) m_b3 (
      .width(width_b3),
      .value(value_b3)
  );
  mid_byte #(
      .P(12'(5))
  ) m_b12 (
      .width(width_b12),
      .value(value_b12)
  );
  mid_byte #(
      .P(16'sd5)
  ) m_b16s (
      .width(width_b16s),
      .value(value_b16s)
  );
  initial begin
    #1;
    `checkd(width_b8, 8);
    `checkd(value_b8, 5);
    `checkd(width_b5, 8);
    `checkd(value_b5, 5);
    `checkd(width_b16, 8);
    `checkd(value_b16, 5);
    `checkd(width_b3, 8);
    `checkd(value_b3, 5);
    `checkd(width_b12, 8);
    `checkd(value_b12, 5);
    `checkd(width_b16s, 8);
    `checkd(value_b16s, 5);
  end

  // A negative integral value of a real parameter
  logic [63:0] bits_m3;
  mid_bits_r15 #(.P(-3)) m_m3 (.bits(bits_m3));
  initial begin
    #1;
    `checkh(bits_m3, 64'hc008_0000_0000_0000);
  end

  // Values of a typed parameter that its default's constant would make the same, in either order
  longint value_l1, value_l129, value_l128, value_l1b, value_l129b;
  mid_l8 #(.P(8'd1)) m_l1 (.value(value_l1));
  mid_l8 #(.P(8'd129)) m_l129 (.value(value_l129));
  mid_l8 #(.P(8'd128)) m_l128 (.value(value_l128));
  mid_l8b #(.P(8'd129)) m_l129b (.value(value_l129b));
  mid_l8b #(.P(8'd1)) m_l1b (.value(value_l1b));
  logic [63:0] bits_125, bits_1375;
  mid_bits_r0 #(.P(1.25)) m_125 (.bits(bits_125));
  mid_bits_r0 #(.P(1.375)) m_1375 (.bits(bits_1375));
  logic [63:0] bits_n2, bits_n254;
  mid_bits_rneg #(.P(-8'sd2)) m_n2 (.bits(bits_n2));
  mid_bits_rneg #(.P(8'd254)) m_n254 (.bits(bits_n254));
  int len_ar, len_br;
  byte first_ar, first_br;
  mid_str #(
      .P("ar")
  ) m_ar (
      .len(len_ar),
      .first(first_ar)
  );
  mid_str #(
      .P("br")
  ) m_br (
      .len(len_br),
      .first(first_br)
  );
  initial begin
    #1;
    `checkd(value_l1, 1);
    `checkd(value_l129, 129);
    `checkd(value_l128, 128);
    `checkd(value_l129b, 129);
    `checkd(value_l1b, 1);
    `checkh(bits_125, 64'h3ff4_0000_0000_0000);
    `checkh(bits_1375, 64'h3ff6_0000_0000_0000);
    `checkh(bits_n2, 64'hc000_0000_0000_0000);
    `checkh(bits_n254, 64'h406f_c000_0000_0000);
    `checkd(len_ar, 2);
    `checkd(first_ar, "a");
    `checkd(len_br, 2);
    `checkd(first_br, "b");
  end

  // Values of typed parameters that the type of the default's constant would make the same as
  // each other or as the default
  logic [63:0] bits_41, bits_44, bits_34, bits_r0nz, bits_r004;
  mid_bits_r3 #(.P(4.1)) m_41 (.bits(bits_41));
  mid_bits_r3 #(.P(4.4)) m_44 (.bits(bits_44));
  mid_bits_r3 #(.P(3.4)) m_34 (.bits(bits_34));
  mid_bits_r0 #(.P(-0.0)) m_r0nz (.bits(bits_r0nz));
  mid_bits_r0 #(.P(0.4)) m_r004 (.bits(bits_r004));
  int len_ax;
  byte first_ax;
  mid_str #(
      .P("ax")
  ) m_ax (
      .len(len_ax),
      .first(first_ax)
  );
  logic [15:0] value_sab, value_scb, value_sax, value_sneg;
  logic [8:0] value_u105;
  mid_l16 #(.P("ab")) m_sab (.value(value_sab));
  mid_l16 #(.P("cb")) m_scb (.value(value_scb));
  mid_l16 #(.P("ax")) m_sax (.value(value_sax));
  mid_l9 #(.P(9'h105)) m_u105 (.value(value_u105));
  mid_s16 #(.P(8'shff)) m_sneg (.value(value_sneg));
  // Values a parameter's type makes different though they are the same as of the wider of
  // their widths, or as reals: an integer rounded to a real, or one of other signedness
  logic [63:0] value_l64o, value_l64d, value_l64bd, value_l64bo;
  mid_l64 #(.P(9007199254740992.0)) m_l64o (.value(value_l64o));
  mid_l64 m_l64d (.value(value_l64d));
  mid_l64b m_l64bd (.value(value_l64bd));
  mid_l64b #(.P(9007199254740992.0)) m_l64bo (.value(value_l64bo));
  logic [15:0] value_k16s_o, value_k16s_d, value_k16u_o, value_k16u_d;
  mid_k16s #(.P(8'hff)) m_k16s_o (.value(value_k16s_o));
  mid_k16s m_k16s_d (.value(value_k16s_d));
  mid_k16u #(.P(8'shff)) m_k16u_o (.value(value_k16u_o));
  mid_k16u m_k16u_d (.value(value_k16u_d));
  logic [63:0] bits_kreal_o, bits_kreal_d;
  mid_kreal #(.P(8'hff)) m_kreal_o (.bits(bits_kreal_o));
  mid_kreal m_kreal_d (.bits(bits_kreal_d));
  int value_kint_o, value_kint_d;
  mid_kint #(.P(8'hff)) m_kint_o (.value(value_kint_o));
  mid_kint m_kint_d (.value(value_kint_d));
  // Strings of the same last characters
  localparam string SAR = "ar";
  localparam string SBR = "br";
  int len_sar, len_sbr;
  byte first_sar, first_sbr;
  mid_str2 #(
      .P(SAR)
  ) m_sar (
      .len(len_sar),
      .first(first_sar)
  );
  mid_str2 #(
      .P(SBR)
  ) m_sbr (
      .len(len_sbr),
      .first(first_sbr)
  );
  // The same value as the default, as of the parameter's type, shares its library
  logic [15:0] value_s8d, value_s8ff, value_s8one;
  mid_s8 m_s8d (.value(value_s8d));
  mid_s8 #(.P(8'shff)) m_s8ff (.value(value_s8ff));
  mid_s8 #(.P(16'sh0001)) m_s8one (.value(value_s8one));
  initial begin
    #1;
    `checkh(value_l64o, 64'h0020_0000_0000_0000);
    `checkh(value_l64d, 64'h0020_0000_0000_0001);
    `checkh(value_l64bd, 64'h0020_0000_0000_0001);
    `checkh(value_l64bo, 64'h0020_0000_0000_0000);
    `checkh(value_k16s_o, 16'h00ff);
    `checkh(value_k16s_d, 16'hffff);
    `checkh(value_k16u_o, 16'hffff);
    `checkh(value_k16u_d, 16'h00ff);
    `checkh(bits_kreal_o, $realtobits(255.0));
    `checkh(bits_kreal_d, $realtobits(-1.0));
    `checkd(value_kint_o, 255);
    `checkd(value_kint_d, -1);
    `checkh(value_s8d, 16'hffff);
    `checkh(value_s8ff, 16'hffff);
    `checkh(value_s8one, 16'h0001);
    `checkd(len_sar, 2);
    `checkd(first_sar, "a");
    `checkd(len_sbr, 2);
    `checkd(first_sbr, "b");
  end
  initial begin
    #1;
    `checkh(bits_41, $realtobits(4.1));
    `checkh(bits_44, $realtobits(4.4));
    `checkh(bits_34, $realtobits(3.4));
    `checkh(bits_r0nz, 64'h8000_0000_0000_0000);
    `checkh(bits_r004, $realtobits(0.4));
    `checkd(len_ax, 2);
    `checkd(first_ax, "a");
    `checkh(value_sab, 16'h6162);
    `checkh(value_scb, 16'h6362);
    `checkh(value_sax, 16'h6178);
    `checkh(value_u105, 9'h105);
    `checkh(value_sneg, 16'hffff);
  end

  // Of a type not known when named, of values equal as integers
  longint value_td5, value_td4d5, value_tdd, value_td2d3, value_tdm2, value_tdfe, value_td2;
  longint value_td76, value_tdo;
  mid_tdef #(.P(5)) m_td5 (.value(value_td5));
  mid_tdef #(.P(4'd5)) m_td4d5 (.value(value_td4d5));
  mid_tdef m_tdd (.value(value_tdd));
  mid_tdef #(.P(2'd3)) m_td2d3 (.value(value_td2d3));
  mid_tdef #(.P(-2)) m_tdm2 (.value(value_tdm2));
  mid_tdef #(.P(32'hffff_fffe)) m_tdfe (.value(value_tdfe));
  mid_tdef #(.P(2)) m_td2 (.value(value_td2));
  // verilator lint_off REALCVT
  mid_tdef #(.P(7.6)) m_td76 (.value(value_td76));
  // verilator lint_on REALCVT
  mid_tdef #(.P('1)) m_tdo (.value(value_tdo));
  logic [6:0] value_tf1, value_tfo, value_tfd;
  mid_tfill #(.P(1'b1)) m_tf1 (.value(value_tf1));
  mid_tfill #(.P('1)) m_tfo (.value(value_tfo));
  mid_tfill m_tfd (.value(value_tfd));
  logic [63:0] bits_rdm3, bits_rdd, bits_rdfe;
  mid_rdef #(.P(-3)) m_rdm3 (.bits(bits_rdm3));
  mid_rdef m_rdd (.bits(bits_rdd));
  mid_rdef #(.P(8'shfe)) m_rdfe (.bits(bits_rdfe));
  initial begin
    #1;
    `checkd(value_td5, 5);
    `checkd(value_td4d5, 5);
    `checkd(value_tdd, 3);
    `checkd(value_td2d3, 3);
    `checkh(value_tdm2, 64'hff_ffff_fffe);
    `checkh(value_tdfe, 64'h00_ffff_fffe);
    `checkd(value_td2, 2);
    `checkd(value_td76, 8);
    `checkh(value_tdo, 64'hff_ffff_ffff);
    `checkh(value_tf1, 7'h01);
    `checkh(value_tfo, 7'h7f);
    `checkh(value_tfd, 7'h7f);
    `checkh(bits_rdm3, $realtobits(-3.0));
    `checkh(bits_rdd, $realtobits(1.5));
    `checkh(bits_rdfe, $realtobits(-2.0));
  end

  // A fill, or X and Z bits, as of a typed parameter's type
  logic [6:0] value_f7o, value_f7z, value_f7d;
  logic [99:0] value_f100o;
  integer value_fio;
  logic [6:0] value_x7x, value_x7z;
  byte value_xbx, value_xb5;
  mid_f7 #(.P('1)) m_f7o (.value(value_f7o));
  mid_f7 #(.P('0)) m_f7z (.value(value_f7z));
  mid_f7 #(.P('x)) m_f7x (.value());
  mid_f7 m_f7d (.value(value_f7d));
  mid_f100 #(.P('1)) m_f100o (.value(value_f100o));
  mid_f100 m_f100d (.value());
  mid_fint #(.P('1)) m_fio (.value(value_fio));
  mid_fint m_fid (.value());
  mid_x7 #(.P(7'b000x101)) m_x7x (.value(value_x7x));
  mid_x7 #(.P(7'b000z101)) m_x7z (.value(value_x7z));
  mid_x7 m_x7d (.value());
  mid_xb #(.P(8'bx000_0101)) m_xbx (.value(value_xbx));
  mid_xb #(.P(8'd5)) m_xb5 (.value(value_xb5));
  mid_xb m_xbd (.value());
  initial begin
    #1;
    `checkh(value_f7o, 7'h7f);
    `checkh(value_f7z, 7'h00);
    `checkh(value_f7d, 7'd19);
    `checkh(value_f100o, {100{1'b1}});
    `checkh(value_fio, 32'hffff_ffff);
    `checkh(value_x7x, 7'd5);
    `checkh(value_x7z, 7'd5);
    `checkh(value_xbx, 8'd5);
    `checkh(value_xb5, 8'd5);
  end

  // A default as the instance gives it: of another parameter, or not yet constant
  int value_dep4, value_dep45, value_dep54;
  longint value_uw, value_uw4;
  mid_dep #(.N(4)) m_dep4 (.value(value_dep4));
  mid_dep #(
      .N(4),
      .P(5)
  ) m_dep45 (
      .value(value_dep45)
  );
  mid_dep #(
      .P(5),
      .N(4)
  ) m_dep54 (
      .value(value_dep54)
  );
  mid_udep m_uw (.value(value_uw));
  mid_udep #(.P(4)) m_uw4 (.value(value_uw4));
  initial begin
    #1;
    `checkd(value_dep4, 5);
    `checkd(value_dep45, 5);
    `checkd(value_dep54, 5);
    `checkd(value_uw, 4);
    `checkd(value_uw4, 4);
  end

  // A default as of the other values as their parameters take them, in any order
  int value_db75, value_db57, value_db5;
  int value_nw, value_nwd, value_nwn, value_nwnr;
  longint value_rgd, value_rg4, value_rg5, value_rg1;
  mid_dbits #(
      .P(7),
      .N(7'd5)
  ) m_db75 (
      .value(value_db75)
  );
  mid_dbits #(
      .N(7'd5),
      .P(7)
  ) m_db57 (
      .value(value_db57)
  );
  mid_dbits #(.N(7'd5)) m_db5 (.value(value_db5));
  mid_narrow #(.P(262)) m_nw (.value(value_nw));
  mid_narrow m_nwd (.value(value_nwd));
  mid_narrow #(
      .N(9'h105),
      .P(262)
  ) m_nwn (
      .value(value_nwn)
  );
  mid_narrow #(
      .P(262),
      .N(9'h105)
  ) m_nwnr (
      .value(value_nwnr)
  );
  mid_range m_rgd (.value(value_rgd));
  mid_range #(
      .N(4'd9),
      .P(4'd4)
  ) m_rg4 (
      .value(value_rg4)
  );
  mid_range #(
      .P(4'd5),
      .N(4'd9)
  ) m_rg5 (
      .value(value_rg5)
  );
  mid_range #(.P(2'd1)) m_rg1 (.value(value_rg1));
  initial begin
    #1;
    `checkd(value_db75, 7);
    `checkd(value_db57, 7);
    `checkd(value_db5, 32);
    `checkd(value_nw, 262);
    `checkd(value_nwd, 6);
    `checkd(value_nwn, 262);
    `checkd(value_nwnr, 262);
    `checkd(value_rgd, 512);
    `checkd(value_rg4, 512);
    `checkd(value_rg5, 513);
    `checkd(value_rg1, 513);
  end

  // Of others not known when named, so not converted, then proven of the default only as
  // constants
  int width_ukq5, width_ukq85, width_ukn4, width_ukd, width_uks;
  longint value_ukq5, value_ukq85, value_ukn4, value_ukd, value_uks;
  mid_unk #(
      .Q(5)
  ) m_ukq5 (
      .width(width_ukq5),
      .value(value_ukq5)
  );
  mid_unk #(
      .Q(8'd5)
  ) m_ukq85 (
      .width(width_ukq85),
      .value(value_ukq85)
  );
  mid_unk #(
      .N(4),
      .Q(2)
  ) m_ukn4 (
      .width(width_ukn4),
      .value(value_ukn4)
  );
  mid_unk m_ukd (
      .width(width_ukd),
      .value(value_ukd)
  );
  mid_unk #(
      .S(4'd3),
      .N(4),
      .Q(4)
  ) m_uks (
      .width(width_uks),
      .value(value_uks)
  );
  // An integral value of the default a real is rounded to
  int value_ri4, value_rid, value_ri5;
  mid_rint #(.P(4)) m_ri4 (.value(value_ri4));
  mid_rint m_rid (.value(value_rid));
  mid_rint #(.P(5)) m_ri5 (.value(value_ri5));
  // A string default not constant
  int len_sdd, len_sdab, len_sdzz;
  byte first_sdd, first_sdab, first_sdzz;
  mid_sdep m_sdd (
      .len(len_sdd),
      .first(first_sdd)
  );
  mid_sdep #(
      .P("ab")
  ) m_sdab (
      .len(len_sdab),
      .first(first_sdab)
  );
  mid_sdep #(
      .P("zzz")
  ) m_sdzz (
      .len(len_sdzz),
      .first(first_sdzz)
  );
  initial begin
    #1;
    `checkd(width_ukq5, 32);
    `checkd(value_ukq5, 5);
    `checkd(width_ukq85, 8);
    `checkd(value_ukq85, 5);
    `checkd(width_ukn4, 32);
    `checkd(value_ukn4, 2);
    `checkd(width_ukd, 32);
    `checkd(value_ukd, 1);
    `checkd(width_uks, 32);
    `checkd(value_uks, 4);
    `checkd(value_ri4, 4);
    `checkd(value_rid, 4);
    `checkd(value_ri5, 5);
    `checkd(len_sdd, 2);
    `checkd(first_sdd, "a");
    `checkd(len_sdab, 2);
    `checkd(first_sdab, "a");
    `checkd(len_sdzz, 3);
    `checkd(first_sdzz, "z");
  end

  // A default reading a localparam, as of its type
  int value_lb255, value_lbd, value_lbm1;
  logic value_lxx, value_lxd, unk_lxx, unk_lxd;
  mid_lpb #(.P(255)) m_lb255 (.value(value_lb255));
  mid_lpb m_lbd (.value(value_lbd));
  mid_lpb #(.P(-1)) m_lbm1 (.value(value_lbm1));
  mid_lpx #(
      .P(1'bx)
  ) m_lxx (
      .value(value_lxx),
      .unk(unk_lxx)
  );
  mid_lpx m_lxd (
      .value(value_lxd),
      .unk(unk_lxd)
  );
  // A value of a parameter of its type, whatever of other parameters is not known
  int value_sx255, value_sxff;
  logic [6:0] value_sxx, value_sxd;
  mid_sx #(.P(8'd255)) m_sx255 (.value(value_sx255));
  mid_sx #(.P(8'shff)) m_sxff (.value(value_sxff));
  mid_sxx #(.P(7'b000x101)) m_sxx (.value(value_sxx));
  mid_sxx m_sxd (.value(value_sxd));
  // Defaults of a chain, of the values read only
  int value_ch1, value_ch1b, value_chd, value_ch15;
  mid_chain #(.P0(1)) m_ch1 (.value(value_ch1));
  mid_chain #(.P0(32'd1)) m_ch1b (.value(value_ch1b));
  mid_chain m_chd (.value(value_chd));
  mid_chain #(.P15(15)) m_ch15 (.value(value_ch15));
  initial begin
    #1;
    `checkd(value_lb255, 255);
    `checkd(value_lbd, -1);
    `checkd(value_lbm1, -1);
    `checkd(unk_lxx, 1'b1);
    `checkd(value_lxd, 1'b0);
    `checkd(unk_lxd, 1'b0);
    `checkd(value_sx255, -1);
    `checkd(value_sxff, -1);
    `checkh(value_sxx, 7'd5);
    `checkh(value_sxd, 7'd0);
    `checkd(value_ch1, 16);
    `checkd(value_ch1b, 16);
    `checkd(value_chd, 15);
    `checkd(value_ch15, 15);
  end

  // A fill to a parameter declared with a signing is of its width where read
  int width_sf0, width_sf1, width_sfx, width_sfz, width_sfd;
  logic neg_sf0, neg_sf1;
  mid_sfill #(
      .P('0)
  ) m_sf0 (
      .width(width_sf0),
      .neg(neg_sf0)
  );
  mid_sfill #(
      .P('1)
  ) m_sf1 (
      .width(width_sf1),
      .neg(neg_sf1)
  );
  mid_sfill #(
      .P('x)
  ) m_sfx (
      .width(width_sfx),
      .neg()
  );
  mid_sfill #(
      .P('z)
  ) m_sfz (
      .width(width_sfz),
      .neg()
  );
  mid_sfill m_sfd (
      .width(width_sfd),
      .neg()
  );
  // A string of the default, whatever the default of another string
  int len_stx, len_std, len_sty;
  byte first_stx;
  mid_stdep #(
      .T("x")
  ) m_stx (
      .len(len_stx),
      .first(first_stx)
  );
  mid_stdep m_std (
      .len(len_std),
      .first()
  );
  mid_stdep #(
      .T("y")
  ) m_sty (
      .len(len_sty),
      .first()
  );
  // A type of the value of an earlier parameter
  logic [15:0] value_ewff, value_ew0f, value_ewf0;
  mid_ewidth #(
      .N(8),
      .P(8'hff)
  ) m_ewff (
      .value(value_ewff)
  );
  mid_ewidth #(
      .N(8),
      .P(8'h0f)
  ) m_ew0f (
      .value(value_ew0f)
  );
  mid_ewidth #(
      .N(8),
      .P(8'hf0)
  ) m_ewf0 (
      .value(value_ewf0)
  );
  // Strings that, written together, would read the same
  int len_sqa, len_sqb;
  mid_strq #(
      .P("x_Q=y"),
      .Q("z")
  ) m_sqa (
      .len(len_sqa)
  );
  mid_strq #(
      .P("x"),
      .Q("y_Q=z")
  ) m_sqb (
      .len(len_sqb)
  );
  // A default reading a package's parameter, as of its type
  int value_pk255, value_pkd, value_pkm1;
  mid_pkdef #(.P(255)) m_pk255 (.value(value_pk255));
  mid_pkdef m_pkd (.value(value_pkd));
  mid_pkdef #(.P(-1)) m_pkm1 (.value(value_pkm1));
  // A default reading a package's real, so not proven, and one reading two parameters
  logic [63:0] bits_pr25, bits_prd, bits_pr3;
  int value_tw35, value_twd, value_tw36;
  mid_pkreal #(.P(2.5)) m_pr25 (.bits(bits_pr25));
  mid_pkreal m_prd (.bits(bits_prd));
  mid_pkreal #(.P(3.0)) m_pr3 (.bits(bits_pr3));
  mid_two #(
      .A(3),
      .P(5)
  ) m_tw35 (
      .value(value_tw35)
  );
  mid_two m_twd (.value(value_twd));
  mid_two #(
      .A(3),
      .P(6)
  ) m_tw36 (
      .value(value_tw36)
  );
  initial begin
    #1;
    `checkd(width_sf0, 1);
    `checkh(bits_pr25, $realtobits(2.5));
    `checkh(bits_prd, $realtobits(2.5));
    `checkh(bits_pr3, $realtobits(3.0));
    `checkd(value_tw35, 5);
    `checkd(value_twd, 3);
    `checkd(value_tw36, 6);
    `checkd(neg_sf0, 1'b0);
    `checkd(width_sf1, 1);
    `checkd(neg_sf1, 1'b1);
    `checkd(width_sfx, 1);
    `checkd(width_sfz, 1);
    `checkd(width_sfd, 8);
    `checkd(len_stx, 2);
    `checkd(first_stx, "a");
    `checkd(len_std, 2);
    `checkd(len_sty, 2);
    `checkh(value_ewff, 16'hff);
    `checkh(value_ew0f, 16'h0f);
    `checkh(value_ewf0, 16'hf0);
    `checkd(len_sqa, 51);
    `checkd(len_sqb, 15);
    `checkd(value_pk255, 255);
    `checkd(value_pkd, -1);
    `checkd(value_pkm1, -1);
  end

  // Values of a string parameter as strings
  int len_cx, len_c78, len_c0078, len_cab, len_c6162, len_cd;
  byte first_cx, first_c78, first_c0078, first_cab, first_c6162, first_cd;
  mid_strc #(
      .P("x")
  ) m_cx (
      .len(len_cx),
      .first(first_cx)
  );
  mid_strc #(
      .P(string'(8'h78))
  ) m_c78 (
      .len(len_c78),
      .first(first_c78)
  );
  mid_strc #(
      .P(string'(16'h0078))
  ) m_c0078 (
      .len(len_c0078),
      .first(first_c0078)
  );
  mid_strc #(
      .P("ab")
  ) m_cab (
      .len(len_cab),
      .first(first_cab)
  );
  mid_strc #(
      .P(string'(16'h6162))
  ) m_c6162 (
      .len(len_c6162),
      .first(first_c6162)
  );
  mid_strc m_cd (
      .len(len_cd),
      .first(first_cd)
  );
  initial begin
    #1;
    `checkd(len_cx, 1);
    `checkd(first_cx, "x");
    `checkd(len_c78, 1);
    `checkd(first_c78, "x");
    `checkd(len_c0078, 1);
    `checkd(first_c0078, "x");
    `checkd(len_cab, 2);
    `checkd(first_cab, "a");
    `checkd(len_c6162, 2);
    `checkd(first_c6162, "a");
    `checkd(len_cd, 1);
    `checkd(first_cd, "x");
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module wrap #(
    parameter string MODE = "REAL"
) (
    output int width,
    output longint value
);
  mid #(.P(MODE == "BYPASS")) u (
      .width(width),
      .value(value)
  );
endmodule

module mid #(
    parameter P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module mid_sgn #(
    parameter P = 0
) (
    output bit sgn
);
  /*verilator hier_block*/
  assign sgn = ((P - P - 1) >>> 1) == (P - P - 1);
endmodule

module mid_real #(
    parameter P = 1.0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module mid_q #(
    parameter P = 0,
    parameter Q = P + 1
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(Q);
  assign value = longint'(Q);
endmodule

module mid_bits #(
    parameter P = 0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits2 #(
    parameter P = 0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits_real #(
    parameter P = 1.0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_signed #(
    parameter signed P = 7'd5
) (
    output int width,
    output longint value,
    output bit sgn
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
  assign sgn = ((P - P - 1) >>> 1) == (P - P - 1);
endmodule

// verilator lint_off WIDTHEXPAND
module mid_typed #(
    parameter int P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule
// verilator lint_on WIDTHEXPAND

module mid_sgnonly #(
    parameter signed P = 8'd5
) (
    output int width,
    output longint value,
    output bit sgn
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
  assign sgn = ((P - P - 1) >>> 1) == (P - P - 1);
endmodule

module mid_unsigned #(
    parameter unsigned P = 8'sd5
) (
    output int width,
    output longint value,
    output bit sgn
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
  assign sgn = ((P - P - 1) >>> 1) == (P - P - 1);
endmodule

module mid_bits_rzero #(
    parameter real P = 0.0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits_uzero #(
    parameter P = 0.0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits_r15 #(
    parameter real P = 1.5
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits_r15b #(
    parameter real P = 1.5
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_sgnwidth #(
    parameter signed P = 7'd5
) (
    output int width,
    output longint value,
    output bit sgn
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
  assign sgn = ((P - P - 1) >>> 1) == (P - P - 1);
endmodule

// verilator lint_off WIDTHEXPAND
// verilator lint_off WIDTHTRUNC
module mid_byte #(
    parameter byte P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule
// verilator lint_on WIDTHTRUNC
// verilator lint_on WIDTHEXPAND

// verilator lint_off WIDTHEXPAND
module mid_l8 #(
    parameter logic [7:0] P = 1'b0
) (
    output longint value
);
  /*verilator hier_block*/
  assign value = longint'(P);
endmodule

module mid_l8b #(
    parameter logic [7:0] P = 1'b0
) (
    output longint value
);
  /*verilator hier_block*/
  assign value = longint'(P);
endmodule
// verilator lint_on WIDTHEXPAND

module mid_bits_r0 #(
    parameter real P = 0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_bits_rneg #(
    parameter real P = -2.0
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_str #(
    parameter string P = "x"
) (
    output int len,
    output byte first
);
  /*verilator hier_block*/
  assign len = P.len();
  assign first = P[0];
endmodule

module mid_bits_r3 #(
    parameter real P = 3
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

// verilator lint_off WIDTHEXPAND
module mid_l16 #(
    parameter logic [15:0] P = "x"
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_l9 #(
    parameter logic [8:0] P = 8'h05
) (
    output logic [8:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_s16 #(
    parameter logic signed [15:0] P = -1
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule
// verilator lint_on WIDTHEXPAND

// verilator lint_off REALCVT
module mid_l64 #(
    parameter logic [63:0] P = 64'd9007199254740993
) (
    output logic [63:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_l64b #(
    parameter logic [63:0] P = 64'd9007199254740993
) (
    output logic [63:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule
// verilator lint_on REALCVT

// verilator lint_off WIDTHEXPAND
module mid_k16s #(
    parameter logic [15:0] P = 8'shff
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_k16u #(
    parameter logic [15:0] P = 8'hff
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_kreal #(
    parameter real P = 8'shff
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_kint #(
    parameter int P = 8'shff
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_s8 #(
    parameter logic signed [15:0] P = 16'shffff
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule
// verilator lint_on WIDTHEXPAND

module mid_str2 #(
    parameter string P = "x"
) (
    output int len,
    output byte first
);
  /*verilator hier_block*/
  assign len = P.len();
  assign first = P[0];
endmodule

// verilator lint_off WIDTHEXPAND
// verilator lint_off WIDTHTRUNC
module mid_tdef (
    output longint value
);
  /*verilator hier_block*/
  // Not known when named, see V3Param
  typedef struct packed {logic [39:0] a;} w_t;
  parameter w_t P = 3;
  assign value = longint'(P);
endmodule
// verilator lint_on WIDTHTRUNC
// verilator lint_on WIDTHEXPAND

module mid_f7 #(
    parameter logic [6:0] P = 7'd19
) (
    output logic [6:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_f100 #(
    parameter logic [99:0] P = 100'd3
) (
    output logic [99:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_fint #(
    parameter integer P = 7
) (
    output integer value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_x7 #(
    parameter bit [6:0] P = 7'd19
) (
    output logic [6:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_xb #(
    parameter byte P = 0
) (
    output byte value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_dep #(
    parameter int N = 3,
    parameter int P = N + 1
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_udep #(
    parameter A = 2,
    parameter P = A * 2
) (
    output longint value
);
  /*verilator hier_block*/
  assign value = longint'(P);
endmodule

module mid_strc #(
    parameter string P = "x"
) (
    output int len,
    output byte first
);
  /*verilator hier_block*/
  assign len = P.len();
  assign first = P[0];
endmodule

module mid_rdef (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  // Not known when named, so no value of the block is
  typedef struct packed {logic [3:0] a;} s_t;
  parameter s_t S = '0;
  parameter real P = 1.5;
  assign bits = $realtobits(P);
endmodule

// verilator lint_off WIDTHEXPAND
module mid_tfill (
    output logic [6:0] value
);
  /*verilator hier_block*/
  typedef struct packed {logic [6:0] a;} u_t;
  parameter u_t P = '1;
  assign value = P;
endmodule
// verilator lint_on WIDTHEXPAND

// verilator lint_off WIDTHEXPAND
// verilator lint_off WIDTHTRUNC
module mid_dbits #(
    parameter int N = 1,
    parameter int P = $bits(N)
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_narrow #(
    parameter byte N = 9'h105,
    parameter int P = N + 1
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_range #(
    parameter bit [2:0] N = 3'd1,
    parameter logic [N:0] P = 0
) (
    output longint value
);
  /*verilator hier_block*/
  assign value = 64'($bits(P)) * 64'd256 + 64'(P);
endmodule
// verilator lint_on WIDTHTRUNC
// verilator lint_on WIDTHEXPAND

module mid_unk (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  typedef struct packed {logic [3:0] a;} s_t;
  parameter s_t S = '0;
  parameter int N = 1;
  parameter Q = N + int'(S);
  assign width = $bits(Q);
  assign value = longint'(Q);
endmodule

module mid_sdep #(
    parameter string A = "a",
    parameter string P = {A, "b"}
) (
    output int len,
    output byte first
);
  /*verilator hier_block*/
  assign len = P.len();
  assign first = P[0];
endmodule

// verilator lint_off REALCVT
module mid_rint #(
    parameter int P = 4.4
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule
// verilator lint_on REALCVT

module mid_lpb (
    output int value
);
  /*verilator hier_block*/
  localparam byte L = 8'hff;
  parameter int P = int'(L);
  assign value = P;
endmodule

module mid_lpx (
    output logic value,
    output logic unk
);
  /*verilator hier_block*/
  localparam bit L = 1'bx;
  parameter logic P = L;
  assign value = P;
  assign unk = $isunknown(P);
endmodule

module mid_sx #(
    parameter string S = {"a", "b"},
    parameter byte P = 0
) (
    output int value
);
  /*verilator hier_block*/
  assign value = int'(P);
endmodule

module mid_sxx #(
    parameter string S = {"a", "b"},
    parameter bit [6:0] P = 0
) (
    output logic [6:0] value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_chain #(
    parameter int P0 = 0,
    parameter int P1 = P0 + 1,
    parameter int P2 = P1 + 1,
    parameter int P3 = P2 + 1,
    parameter int P4 = P3 + 1,
    parameter int P5 = P4 + 1,
    parameter int P6 = P5 + 1,
    parameter int P7 = P6 + 1,
    parameter int P8 = P7 + 1,
    parameter int P9 = P8 + 1,
    parameter int P10 = P9 + 1,
    parameter int P11 = P10 + 1,
    parameter int P12 = P11 + 1,
    parameter int P13 = P12 + 1,
    parameter int P14 = P13 + 1,
    parameter int P15 = P14 + 1
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P15;
endmodule

module mid_sfill #(
    parameter signed P = 8'd3
) (
    output int width,
    output logic neg
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign neg = P < 0;
endmodule

module mid_stdep #(
    parameter string T = "x",
    parameter string S = {"a", T}
) (
    output int len,
    output byte first
);
  /*verilator hier_block*/
  assign len = S.len();
  assign first = S[0];
endmodule

module mid_ewidth #(
    parameter int N = 4,
    parameter logic [N-1:0] P = '0
) (
    output logic [15:0] value
);
  /*verilator hier_block*/
  assign value = 16'(P);
endmodule

module mid_strq #(
    parameter string P = "",
    parameter string Q = ""
) (
    output int len
);
  /*verilator hier_block*/
  assign len = P.len() * 10 + Q.len();
endmodule

module mid_pkdef #(
    parameter int P = int'(hier_param_pkg::PL)
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule

module mid_pkreal #(
    parameter real P = hier_param_pkg::PR
) (
    output logic [63:0] bits
);
  /*verilator hier_block*/
  assign bits = $realtobits(P);
endmodule

module mid_two #(
    parameter int A = 1,
    parameter int B = 2,
    parameter int P = A + B
) (
    output int value
);
  /*verilator hier_block*/
  assign value = P;
endmodule
