// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // An unsized value wider than 32 bits is truncated to the untyped parameter's 32 bits
  int width;
  longint value;
  // verilator lint_off WIDTHTRUNC
  mid #(.P('h1_0000_0005)) u (
      .width(width),
      .value(value)
  );
  // verilator lint_on WIDTHTRUNC
  // And so equal to 32'd5, sharing its library
  int width_32d5;
  longint value_32d5;
  mid #(
      .P(32'd5)
  ) u_32d5 (
      .width(width_32d5),
      .value(value_32d5)
  );
  // Likewise for an unsigned default
  int width_u, width_u32d5;
  longint value_u, value_u32d5;
  // verilator lint_off WIDTHTRUNC
  wide_u #(
      .P('h1_0000_0005)
  ) u_u (
      .width(width_u),
      .value(value_u)
  );
  // verilator lint_on WIDTHTRUNC
  wide_u #(
      .P(32'd5)
  ) u_u32d5 (
      .width(width_u32d5),
      .value(value_u32d5)
  );
  // An unsized value is apart from a sized value of its digits, in either order, also for a
  // parameter declared with a signing
  int width_us, width_s36, width_s36b, width_usb;
  longint value_us, value_s36, value_s36b, value_usb;
  // verilator lint_off WIDTHTRUNC
  ms #(
      .P('sh1_0000_0005)
  ) u_us (
      .width(width_us),
      .value(value_us)
  );
  ms #(
      .P(36'sh1_0000_0005)
  ) u_s36 (
      .width(width_s36),
      .value(value_s36)
  );
  ms2 #(
      .P(36'sh1_0000_0005)
  ) u_s36b (
      .width(width_s36b),
      .value(value_s36b)
  );
  ms2 #(
      .P('sh1_0000_0005)
  ) u_usb (
      .width(width_usb),
      .value(value_usb)
  );
  int width_sg_us, width_sg_36, width_sg_36b, width_sg_usb;
  longint value_sg_us, value_sg_36, value_sg_36b, value_sg_usb;
  msg #(
      .P('sh1_0000_0005)
  ) u_sg_us (
      .width(width_sg_us),
      .value(value_sg_us)
  );
  msg #(
      .P(36'h1_0000_0005)
  ) u_sg_36 (
      .width(width_sg_36),
      .value(value_sg_36)
  );
  msg2 #(
      .P(36'h1_0000_0005)
  ) u_sg_36b (
      .width(width_sg_36b),
      .value(value_sg_36b)
  );
  msg2 #(
      .P('sh1_0000_0005)
  ) u_sg_usb (
      .width(width_sg_usb),
      .value(value_sg_usb)
  );
  // verilator lint_on WIDTHTRUNC
  // Of unsized values, which keep their width in expressions, also as of a declared signing
  logic eq_l, eq_lu;
  logic [7:0] o8_l;
  lint_eq #(
      .MAX(5)
  ) u_eq_l (
      .q(4'd5),
      .eq(eq_l)
  );
  lint_equ #(
      .MAX(5)
  ) u_eq_lu (
      .q(4'd5),
      .eq(eq_lu)
  );
  lint_o8 #(.N(5)) u_o8_l (.o8(o8_l));
  // An unsized value wider than 32 bits is of its width
  int width_big;
  logic [32:0] value_big;
  // verilator lint_off WIDTHTRUNC
  wide_big #(
      .P(4294967296)
  ) u_big (
      .width(width_big),
      .value(value_big)
  );
  // verilator lint_on WIDTHTRUNC
  initial begin
    #1;
    `checkd(width_big, 33);
    `checkd(value_big, 33'h1_0000_0000);
    `checkd(eq_l, 1'b1);
    `checkd(eq_lu, 1'b1);
    `checkd(o8_l, 8'd5);
  end

  initial begin
    #1;
    `checkd(width_us, 32);
    `checkd(value_us, 5);
    `checkd(width_s36, 36);
    `checkd(value_s36, 64'h1_0000_0005);
    `checkd(width_s36b, 36);
    `checkd(value_s36b, 64'h1_0000_0005);
    `checkd(width_usb, 32);
    `checkd(value_usb, 5);
    `checkd(width_sg_us, 32);
    `checkd(value_sg_us, 5);
    `checkd(width_sg_36, 36);
    `checkd(value_sg_36, 64'h1_0000_0005);
    `checkd(width_sg_36b, 36);
    `checkd(value_sg_36b, 64'h1_0000_0005);
    `checkd(width_sg_usb, 32);
    `checkd(value_sg_usb, 5);
  end

  initial begin
    #1;
    `checkd(width, 32);
    `checkd(width_u, 32);
    `checkd(value_u, 5);
    `checkd(width_u32d5, 32);
    `checkd(value_u32d5, 5);
    `checkd(value, 5);
    `checkd(width_32d5, 32);
    `checkd(value_32d5, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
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

module wide_u #(
    parameter P = 32'd0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module ms #(
    parameter P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module ms2 #(
    parameter P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module msg #(
    parameter signed P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module msg2 #(
    parameter signed P = 0
) (
    output int width,
    output longint value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = longint'(P);
endmodule

module lint_eq #(
    parameter MAX = 9
) (
    input logic [3:0] q,
    output logic eq
);
  /*verilator hier_block*/
  assign eq = q == MAX;
endmodule

module lint_equ #(
    parameter unsigned MAX = 9
) (
    input logic [3:0] q,
    output logic eq
);
  /*verilator hier_block*/
  assign eq = q == MAX;
endmodule

module lint_o8 #(
    parameter N = 1
) (
    output logic [7:0] o8
);
  /*verilator hier_block*/
  assign o8 = N;
endmodule

module wide_big #(
    parameter P = 33'd0
) (
    output int width,
    output logic [32:0] value
);
  /*verilator hier_block*/
  assign width = $bits(P);
  assign value = P[32:0];
endmodule
