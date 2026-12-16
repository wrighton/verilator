// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Bit-stream casts of a source sized only at run time: an error when the source is not a whole
// number of the elements of a queue or dynamic array destination, or not the size of a fixed-size
// one (IEEE 1800-2023 6.24.3), whose result is not checked, also when it is never read, and none
// otherwise

module t;
  typedef byte byte_q_t[$];
  typedef byte byte_d_t[];
  typedef int int_d_t[];
  // A typed let formal casts its actual (IEEE 1800-2023 11.12)
  let first_word(int_d_t a) = a[0];
  typedef bit [2:0][7:0] p24_t;
  typedef byte f3_t[3];
  typedef struct {
    byte a;
    shortint b;
  } s24_t;

  initial begin
    byte dq[$];
    bit [11:0] s12[$];
    s12 = {12'habc};
    // Not a whole number of bytes
    dq = byte_q_t'({>>{s12}});
    `checkh(dq.size(), 2);
    `checkh(dq[0], 8'hab);
    `checkh(dq[1], 8'hc0);
    dq = byte_q_t'({<<4{s12}});
    begin
      byte_d_t dd;
      dd = byte_d_t'({>>{s12}});  // Into a dynamic array
      `checkh(dd.size(), 2);
    end
    begin
      byte_d_t d2;
      int j;
      d2 = '{8'h01, 8'h02};
      j = first_word(d2);  // Into a typed let formal
    end
    begin
      int j;
      p24_t p24;
      f3_t f3;
      s24_t s24;
      dq = {8'h12, 8'h34, 8'h56};
      j = int'({>>{dq}});  // Into a fixed-size type of another size
      j = int'(dq);
      dq = {8'h12, 8'h34, 8'h56, 8'h78, 8'h9a};
      j = int'(dq);  // Wider
      dq = {8'h11, 8'h22};
      p24 = p24_t'(dq);  // A packed array
      f3 = f3_t'(dq);  // A fixed-size unpacked array
      s24 = s24_t'(dq);  // An unpacked struct
    end
    begin
      typedef bit [5:0] six_d_t[];
      typedef shortint short_q_t[$];
      string s;
      six_d_t six;
      short_q_t shorts;
      s = "ab";
      six = six_d_t'(s);  // A string, into elements narrower than a byte
      s = "abc";
      shorts = short_q_t'(s);  // Wider than a byte
    end
    // A whole number
    s12 = {12'habc, 12'hdef};
    dq = byte_q_t'({>>{s12}});
    `checkh(dq.size(), 3);
    `checkh(dq[2], 8'hef);
    `checkh(shortint'({>>{dq[0:1]}}), 16'habcd);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
