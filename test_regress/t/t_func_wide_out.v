// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef bit signed [11:0] s12_t;
typedef bit unsigned [11:0] u12_t;
typedef bit signed [69:0] s70_t;
typedef bit unsigned [69:0] u70_t;

import "DPI-C" context function void dpii_inv_s12(
  input s12_t in,
  output s12_t out
);
import "DPI-C" context function void dpii_inv_u12(
  input u12_t in,
  output u12_t out
);
import "DPI-C" context function void dpii_inv_s70(
  input s70_t in,
  output s70_t out
);
import "DPI-C" context function void dpii_inv_u70(
  input s70_t in,
  output u70_t out
);

class Cls #(
    type T = bit
);
  static function void get(inout T value);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    value = ~value;
  endfunction
endclass

class ClsOut;
  function void put(output u70_t value);
    value = 70'h3f_0000_0000_0000_0abc;
  endfunction
endclass

module t;

  parameter MSG_PORT_WIDTH = 4350;
  localparam PAYLOAD_MAX_BITS = 4352;

  reg [MSG_PORT_WIDTH-1:0] msg;

  function void func(output bit [PAYLOAD_MAX_BITS-1:0] data);
`ifdef TEST_NOINLINE
    // verilator no_inline_task
`endif
    data = {PAYLOAD_MAX_BITS{1'b1}};
  endfunction

  s12_t ds12;
  u12_t du12;
  s70_t ds70;
  u70_t du70;
  s12_t qs12;
  u12_t qu12;
  s70_t qs70;
  u70_t qu70;

  initial begin
    // Operator TASKREF 'func' expects 4352 bits on the Function Argument, but Function Argument's VARREF 'msg' generates 4350 bits.
    // verilator lint_off WIDTHEXPAND
    func(msg);
    if (msg !== {MSG_PORT_WIDTH{1'b1}}) $stop;

    begin
      // narrow connect to wide
      ds12 = 12'h234;
      Cls#(s70_t)::get(ds12);
      `checkh(ds12, 12'hdcb);
      ds12 = 12'he34;  // negative if signed
      Cls#(s70_t)::get(ds12);
      `checkh(ds12, 12'h1cb);

      du12 = 12'h244;
      Cls#(u70_t)::get(du12);
      `checkh(du12, 12'hdbb);
      du12 = 12'he34;  // negative if signed
      Cls#(u70_t)::get(du12);
      `checkh(du12, 12'h1cb);

      // wie connect to narrow
      ds70 = 12'h254;
      Cls#(s12_t)::get(ds70);
      `checkh(ds70, 70'h3ffffffffffffffdab);
      ds70 = 12'he34;  // negative if signed
      Cls#(s12_t)::get(ds70);
      `checkh(ds70, 70'h0000000000000001cb);

      du70 = 12'h264;
      Cls#(u12_t)::get(du70);
      `checkh(du70, 70'h000000000000000d9b);
      du70 = 12'he34;  // negative if signed
      Cls#(u12_t)::get(du70);
      `checkh(du70, 70'h0000000000000001cb);
    end

    begin
      // narrow connect to wide
      ds12 = 12'h234;
      dpii_inv_s70(ds12, qs12);
      `checkh(qs12, 12'hdcb);
      ds12 = 12'he34;  // negative if signed
      dpii_inv_s70(ds12, qs12);
      `checkh(qs12, 12'h1cb);

      du12 = 12'h244;
      dpii_inv_u70(du12, qu12);
      `checkh(qu12, 12'hdbb);
      du12 = 12'he34;  // negative if signed
      dpii_inv_u70(ds12, qs12);
      `checkh(qs12, 12'h1cb);

      // wie connect to narrow
      ds70 = 12'h254;
      dpii_inv_s12(ds70, qs70);
      `checkh(qs70, 70'h3ffffffffffffffdab);
      ds70 = 12'he34;  // negative if signed
      dpii_inv_s12(ds70, qs70);
      `checkh(qs70, 70'h0000000000000001cb);

      du70 = 12'h264;
      dpii_inv_u12(du70, qu70);
      `checkh(qu70, 70'h000000000000000d9b);
      du70 = 12'he34;  // negative if signed
      dpii_inv_u12(du70, qu70);
      `checkh(qu70, 70'h0000000000000001cb);
    end

    begin
      // narrow connect to wide output of a method, in a loop
      static ClsOut o = new;
      int ids[2];
      foreach (ids[i]) begin
        u12_t q;
        o.put(q);
        `checkh(q, 12'habc);
      end
    end

    begin
      // Queue, dynamic and associative array elements connected to a wider or narrower
      // output or inout, converted as variables are
      u12_t q12[$];
      u12_t d12[];
      u12_t a12[int];
      s12_t qs12_q[$];
      u70_t q70[$];
      q12 = '{12'h111, 12'h222};
      d12 = new[2];
      put70(q12[0]);
      `checkh(q12[0], 12'habc);
      put70(d12[1]);
      `checkh(d12[1], 12'habc);
      put70(a12[5]);
      `checkh(a12[5], 12'habc);
      // The index is evaluated once
      put70(q12[next_idx()]);
      `checkh(q12[1], 12'habc);
      `checkh(idx_count(), 1);
      // A concatenation holding such an element
      q12[1] = 12'h5a5;
      put70({q12[1], du12});
      `checkh(q12[1], 12'h000);
      `checkh(du12, 12'habc);
      put70({{q12[0]}});
      `checkh(q12[0], 12'habc);
      a12[6] = 12'h5a5;
      put70({{{a12[6]}}});
      `checkh(a12[6], 12'habc);
      d12[0] = 12'h244;
      Cls#(u70_t)::get(d12[0]);
      `checkh(d12[0], 12'hdbb);
      // A queue or associative array element is read and written by the call
      // verilator lint_off SIDEEFFECT
      a12[5] = 12'he34;
      Cls#(u70_t)::get(a12[5]);
      `checkh(a12[5], 12'h1cb);
      q12[1] = 12'h244;
      Cls#(u70_t)::get(q12[1]);
      `checkh(q12[1], 12'hdbb);
      qs12_q = '{12'he34};
      Cls#(s70_t)::get(qs12_q[0]);
      `checkh(qs12_q[0], 12'h1cb);
      q70 = '{70'h264};
      Cls#(u12_t)::get(q70[0]);
      `checkh(q70[0], 70'h000000000000000d9b);
      // verilator lint_on SIDEEFFECT
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

  function automatic void put70(output u70_t value);
    value = 70'h3f_0000_0000_0000_0abc;
  endfunction

  int idx_calls;
  function automatic int next_idx();
    ++idx_calls;
    return 1;
  endfunction
  function automatic int idx_count();
    return idx_calls;
  endfunction
endmodule
