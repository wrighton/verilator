// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2016 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls #(
    parameter P = 1
);
  localparam int NBITS = $bits(P);
endclass

class ClsSigned #(
    parameter signed P = 32'd1
);
endclass

class ClsByte #(
    parameter byte P = 0
);
endclass

// See issue #1991

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class ClsAddr #(
    ADDR = 2
);
  static int marker;
endclass

class SCls #(
    parameter signed P = 5
);
  static int marker;
endclass

class UCls #(
    parameter unsigned P = 5
);
  static int marker;
endclass

class CCls #(
    P = int'(5)
);
  static int marker;
endclass

interface cifc #(
    P = int'(5)
);
endinterface

interface ifc #(
    ADDR = 2
);
endinterface

module t (
    input clk
);

  socket #(3'b000) s0 ();
  socket #(3'b010) s1 ();
  socket #(2'b10) s2 ();
  socket #(2'b11) s3 ();

  // Untyped parameters overridden by a value equal to the default, of another type
  socket_default #(.ADDR(2'd2)) d0 ();
  socket_default #(.SIGNED(4'sb1111)) d1 ();
  socket_default d2 ();
  ifc #(.ADDR(2'd2)) i0 ();

  // An equal value of the same width and signedness is the default
  localparam int W = 2;
  localparam bit signed [31:0] WB = 2;
  ClsAddr #(W) cls_w = new;
  ClsAddr #() cls_dflt = cls_w;
  ClsAddr #(WB) cls_wb = cls_w;

  // An untyped parameter whose default is a cast is of the type of that value, so an equal value
  // of that type is the default
  typedef CCls#(int'(5)) ccls_cast_t;
  CCls #() ccls_dflt;
  ccls_cast_t ccls_cast;
  cifc ci_dflt ();
  virtual cifc #(.P(int'(5))) vci;
  initial begin
    ccls_cast = new;
    ccls_dflt = ccls_cast;
    vci = ci_dflt;
    ccls_cast_t::marker = 7;
    `checkd(CCls#()::marker, 7);
    `checkd(CCls#(5)::marker, 7);
    CCls#(32'd5)::marker = 2;
    `checkd(CCls#()::marker, 7);
  end

  // A parameter given only its signing is of that signing and the width of its value, so an
  // equal value of the default's width is the default, and one of another width is not
  SCls #() scls_dflt;
  SCls #(32'd5) scls_32d5;
  initial begin
    scls_32d5 = new;
    scls_dflt = scls_32d5;
    SCls#(32'd5)::marker = 3;
    `checkd(SCls#()::marker, 3);
    SCls#(4'd5)::marker = 4;
    `checkd(SCls#()::marker, 3);
    `checkd($bits(SCls#(4'd5)::P), 4);
    UCls#(5)::marker = 6;
    `checkd(UCls#()::marker, 6);
    UCls#(8'd5)::marker = 8;
    `checkd(UCls#()::marker, 6);
    `checkd($bits(UCls#(8'd5)::P), 8);
  end

  always_ff @(posedge clk) begin
    if (s0.ADDR != 0) $stop;
    if (s1.ADDR != 2) $stop;
    if (s2.ADDR != 2) $stop;
    if (s3.ADDR != 3) $stop;
    if ($bits(s0.ADDR) != 3) $stop;
    if ($bits(s1.ADDR) != 3) $stop;
    if ($bits(s2.ADDR) != 2) $stop;
    if ($bits(s3.ADDR) != 2) $stop;
    `checkd($bits(d0.ADDR), 2);
    `checkd($bits(d2.ADDR), 32);
    `checkd(d1.SIGNED < 0, 1'b1);
    `checkd(d2.SIGNED > 0, 1'b1);
    `checkd($bits(ClsAddr#(2'd2)::ADDR), 2);
    `checkd($bits(ClsAddr#()::ADDR), 32);
    `checkd($bits(i0.ADDR), 2);
    `checkd(cls_dflt == cls_w, 1'b1);
    `checkd(cls_wb == cls_w, 1'b1);
    // Specializations by equal values of other types are other classes
    ClsAddr#(32'd2)::marker = 5;
    `checkd(ClsAddr#(2'd2)::marker, 0);
    `checkd(ClsAddr#(32'd2)::marker, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // An untyped parameter takes the width of its override, even when the values compare equal
  sub #(.P(1'b1)) u_lone ();
  sub #(.P(1), .Q(5)) u_int_first ();
  sub #(.P(1'b1), .Q(5)) u_bit_second ();
  sub #(.P(1'b1), .Q(6)) u_bit_first ();
  sub #(.P(1), .Q(6)) u_int_second ();
  initial begin
    `checkd($bits(u_lone.P), 1);
    `checkd($bits(u_int_first.P), 32);
    `checkd($bits(u_bit_second.P), 1);
    `checkd($bits(u_bit_first.P), 1);
    `checkd($bits(u_int_second.P), 32);
    `checkd(Cls#(1'b1)::NBITS, 1);
    `checkd(Cls#(1)::NBITS, 32);
  end

  // An untyped parameter takes the signedness of its override, seen in sign extension
  sub #(.S(32'hffff_ffff)) u_unsigned_default ();
  sub #(.S(-2)) u_signed ();
  sub #(.S(32'hffff_fffe)) u_unsigned ();
  sub #(.S($signed(8'hf5))) u_signed8 ();
  sub #(.S(8'hf5)) u_unsigned8 ();
  initial begin
    `checkh(33'(u_unsigned_default.S), 33'h0_ffff_ffff);
    `checkh(33'(u_signed.S), 33'h1_ffff_fffe);
    `checkh(33'(u_unsigned.S), 33'h0_ffff_fffe);
    `checkh(33'(u_signed8.S), 33'h1_ffff_fff5);
    `checkh(33'(u_unsigned8.S), 33'h0_0000_00f5);
  end

  // A 'signed' parameter takes only its width from its value, so overrides equal to the default
  // give the same type, and the assignments are legal (IEEE 1800-2023 8.25)
  initial begin
    ClsSigned #(32'd1) cs_unsigned;
    ClsSigned #(1) cs_signed;
    ClsSigned cs_default;
    cs_default = new;
    cs_unsigned = cs_default;
    cs_signed = cs_default;
  end

  // A typed parameter takes the declared type, so overrides differing only in signedness give
  // the same type, and the assignments are legal (IEEE 1800-2023 8.25)
  initial begin
    ClsByte #(8'sd5) cb_signed;
    ClsByte #(8'd5) cb_unsigned;
    ClsByte #($signed(8'd5)) cb_cast;
    cb_signed = new;
    cb_unsigned = cb_signed;
    cb_cast = cb_signed;
  end

endmodule

module socket #(
    ADDR
) ();
  initial $display("bits %0d, addr %b", $bits(ADDR), ADDR);
endmodule

module socket_default #(
    ADDR = 2,
    SIGNED = 4'b1111
) ();
endmodule

module sub #(
    parameter P = 1,
    parameter Q = 8,
    parameter S = 32'shffff_ffff
) ();
endmodule
