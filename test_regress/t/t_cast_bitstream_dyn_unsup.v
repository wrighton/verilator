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

module t;
  initial begin
    begin : queue_from_dynamic  // Static cast (IEEE 1800-2023 6.24.1, 7.6)
      typedef logic [9:3] q_t[$];
      logic [9:3] d[];
      q_t q;
      d = '{7'h01, 7'h55, 7'h7f};
      q = q_t'(d);
      `checkd(q.size(), 3);
      `checkh(q[0], 7'h01);
      `checkh(q[1], 7'h55);
      `checkh(q[2], 7'h7f);
    end
    begin : dynamic_from_queue  // Static cast (IEEE 1800-2023 6.24.1, 7.6)
      // verilator lint_off ASCRANGE
      typedef bit [0:4] d_t[];
      bit [0:4] q[$];
      // verilator lint_on ASCRANGE
      d_t d;
      q = '{5'h01, 5'h1e, 5'h15};
      d = d_t'(q);
      `checkd(d.size(), 3);
      `checkh(d[0], 5'h01);
      `checkh(d[1], 5'h1e);
      `checkh(d[2], 5'h15);
    end
    begin : queue_of_wider_elements  // Bit-stream cast (IEEE 1800-2023 6.24.3)
      typedef bit [23:0] w_t[$];
      byte bq[$];
      w_t w;
      bq = '{8'h12, 8'h34, 8'h56, 8'h78, 8'h9a, 8'hbc};
      w = w_t'(bq);
      `checkd(w.size(), 2);
      `checkh(w[0], 24'h123456);
      `checkh(w[1], 24'h789abc);
    end
    begin : bytes_from_wider_elements  // Bit-stream cast (IEEE 1800-2023 6.24.3)
      typedef byte b_t[];
      bit [23:0] d[];
      b_t b;
      d = '{24'habcdef, 24'h123456};
      b = b_t'(d);
      `checkd(b.size(), 6);
      `checkh(b[0], 8'hab);
      `checkh(b[1], 8'hcd);
      `checkh(b[2], 8'hef);
      `checkh(b[3], 8'h12);
      `checkh(b[4], 8'h34);
      `checkh(b[5], 8'h56);
    end
    begin : bytes_from_stream  // Bit-stream cast (IEEE 1800-2023 6.24.3, 11.4.14)
      typedef byte b_t[];
      bit [23:0] d[];
      b_t b;
      d = '{24'habcdef, 24'h123456};
      b = b_t'({<<byte{d}});
      `checkd(b.size(), 6);
      `checkh(b[0], 8'h56);
      `checkh(b[1], 8'h34);
      `checkh(b[2], 8'h12);
      `checkh(b[3], 8'hef);
      `checkh(b[4], 8'hcd);
      `checkh(b[5], 8'hab);
    end
    begin : elements_not_byte_multiple  // Bit-stream cast (IEEE 1800-2023 6.24.3)
      typedef bit [9:0] w_t[];
      byte b[];
      w_t w;
      b = '{8'hab, 8'hcd, 8'hef, 8'h01, 8'h23};
      w = w_t'(b);
      `checkd(w.size(), 4);
      `checkh(w[0], 10'h2af);
      `checkh(w[1], 10'h0de);
      `checkh(w[2], 10'h3c0);
      `checkh(w[3], 10'h123);
    end
    begin : packed_from_dynamic  // Bit-stream cast (IEEE 1800-2023 6.24.3)
      typedef logic [44:5] p_t;
      bit [19:0] d[];
      p_t p;
      d = '{20'h12345, 20'h6789a};
      p = p_t'(d);
      `checkh(p, 40'h12345_6789a);
    end
    begin : structs_from_dynamic  // Bit-stream cast (IEEE 1800-2023 6.24.3)
      typedef struct {
        bit [2:0] hi;
        bit [4:0] lo;
      } s_t;
      typedef s_t s_q_t[$];
      bit [23:0] d[];
      s_q_t s;
      d = '{24'habcdef};
      s = s_q_t'(d);
      `checkd(s.size(), 3);
      `checkh(s[0].hi, 3'h5);
      `checkh(s[0].lo, 5'h0b);
      `checkh(s[1].hi, 3'h6);
      `checkh(s[1].lo, 5'h0d);
      `checkh(s[2].hi, 3'h7);
      `checkh(s[2].lo, 5'h0f);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
