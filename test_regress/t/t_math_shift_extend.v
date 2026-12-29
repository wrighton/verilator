// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Check 'one', which is 1, five times in the top bits of 32, also as part of 70 bits
`define checktop(one) \
  `checkh({one, one, one, one, one, 27'h0} >> 20, 32'h0000_0f80); \
  `checkh({one, one, one, one, one, 27'h0} / 16, 32'h0f80_0000); \
  `checkh({{one, one, one, one, one, 27'h0}, c.low}, 70'h3e_0000_0000_0000_0001)
// verilog_format: on

typedef struct {
  bit one;
  int other;
} struct_t;

class Cls;
  bit [6:0] a = 7'h5;
  bit [6:0] b = 7'h5;
  bit [39:0] quad_a = 40'h5_0000_0001;
  bit [39:0] quad_b = 40'h5_0000_0001;
  bit [69:0] wide = 70'h1 << 65;
  bit signed [69:0] signed_wide = -70'sd5;
  bit one = 1'b1;
  bit [6:0] top7 = 7'h40;
  bit [15:0] top16 = 16'h8000;
  struct_t st = '{1'b1, 0};
  int count = 1;
  bit [37:0] low = 38'h1;
  real real_a = 1.5;
  string string_a = "a";
  bit [6:0] array7[2] = '{7'h40, 7'h40};
  bit [6:0] queue7[$] = '{7'h40};
  bit [6:0] dyn7[] = '{7'h40};
  bit [6:0] assoc7[int] = '{2: 7'h40};
  bit [6:0] wild7[*] = '{2: 7'h40};
  string bytes = "\200\200";
  int empty[$];
  int two[$] = '{1, 2};
  function bit get_one();
    return one;
  endfunction
endclass

module t;

  event ev;
  task automatic check_unsigned();
    Cls c = new;
    bit [2:0] shift = 3'(c.empty.size());
    // Results of one bit, as the top bits of an unsigned value
    `checktop(c.a == c.b);
    `checktop(c.quad_a >= c.quad_b);
    `checktop(!(c.quad_a != c.quad_b));
    `checktop(|c.wide);
    `checktop(c.signed_wide < 0);
    `checktop(c.real_a == 1.5);
    `checktop(c.string_a < "b");
    `checktop(c.quad_a == c.quad_b && c.a == c.b);
    `checktop(c.count != 0 ? c.a == c.b : c.quad_a != c.quad_b);
    `checktop(c.count[0] ? c.a == c.b : c.quad_a != c.quad_b);
    `checktop(c.one);
    `checktop(c.st.one);
    `checktop(c.get_one());
    ->ev;
    `checktop(ev.triggered);
    // Of more than one bit
    `checkh({c.top7, c.top7, c.top7, c.top7, 4'h0} / 16, 32'h0810_2040);
    `checkh({c.top7 >> shift, c.top7 >> shift, c.top7 >> shift, c.top7 >> shift, 4'h0} / 16,
            32'h0810_2040);
    `checkh({c.top16, c.top16} >> (shift + 3'h1), 32'h4000_4000);
    `checkh({c.array7[shift[0]] >> shift, c.array7[1] >> shift, c.array7[0] >> shift,
             c.array7[1] >> shift, 4'h0} / 16, 32'h0810_2040);
    `checkh({c.queue7[0] >> shift, c.queue7[0] >> shift, c.queue7[0] >> shift,
             c.queue7[0] >> shift, 4'h0} / 16, 32'h0810_2040);
    `checkh({c.dyn7[0] >> shift, c.dyn7[0] >> shift, c.dyn7[0] >> shift, c.dyn7[0] >> shift,
             4'h0} / 16, 32'h0810_2040);
    `checkh({c.assoc7[2] >> shift, c.assoc7[2] >> shift, c.assoc7[2] >> shift,
             c.assoc7[2] >> shift, 4'h0} / 16, 32'h0810_2040);
    `checkh({c.wild7[2] >> shift, c.wild7[2] >> shift, c.wild7[2] >> shift,
             c.wild7[2] >> shift, 4'h0} / 16, 32'h0810_2040);
    `checkh({c.bytes.getc(0), c.bytes.getc(1), c.bytes.getc(0), c.bytes.getc(1)} >> 4,
            32'h0808_0808);
    // Of the type int, but shifted, divided and compared as unsigned
    `checkh((c.empty.size() - c.two.size()) >> 1, 32'h7fff_ffff);
    `checkh(32'(c.empty.size() - c.two.size()) / 32'd2, 32'h7fff_ffff);
    `checkh(unsigned'(c.empty.size() - c.two.size()) < unsigned'(c.two.size()), 1'b0);
  endtask

  logic in1 = 1;
  logic [1:0] in2 = 2'b11;
  logic [31:0] out;
  logic [7:0] ones = 8'b11111111;
  logic [9:0] ones10 = 10'b1111111111;

  typedef logic [7:0] data_t;

  typedef logic [9:0] ten_t;
  ten_t out10;

  // verilator lint_off WIDTH
  initial begin
    in1 = 1;
    in2 = 0;
    out = data_t'(in1 << in2);
    if (out != 8'b1) $stop;

    in2 = 1;
    out = data_t'(in1 << in2);
    if (out != 8'b10) $stop;

    in2 = 2;
    out = data_t'(in1 << in2);
    if (out != 8'b100) $stop;

    in2 = 3;
    out = data_t'(in1 << in2);
    if (out != 8'b1000) $stop;

    // Check upper bits get cleared when cast
    in2 = 3;
    out = data_t'(ones << in2);
    if (out != 8'b11111000) $stop;

    in2 = 3;
    out = data_t'(ones10 << in2);
    if (out != 8'b11111000) $stop;

    // bug2597
    out = data_t'(10'h208 >> 2);
    if (out != 8'h82) $stop;

    out = data_t'(10'h208 >> 2);
    if (out != 8'h82) $stop;

    out = data_t'('h208 >> 2);
    if (out != 8'h82) $stop;

    out10 = ten_t'('h404 >> 2);
    if (out10 != 10'h101) $stop;

    check_unsigned();

    $write("*-* All Finished *-*\n");
    $finish();
  end
endmodule
