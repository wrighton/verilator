// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Without a raised invalid operation exception, where it is observable and a signaling NaN is
// kept, as an x87 load quiets it, raising the exception
`define checkinv do if (fe && kept) `checkh(raised_invalid(), 0) while(0);
// verilog_format: on

// unique and unique_index of signaling NaNs keep each and raise no invalid operation exception
module t;
  import "DPI-C" function void clear_invalid();
  import "DPI-C" function int raised_invalid();
  import "DPI-C" function int invalid_observable();
  import "DPI-C" function longint unsigned snan_bits(int which);
  real snan1;
  real snan2;
  real q[$];
  real r[$];
  int ri[$];
  int iq[$];
  int iv[$];
  bit fe;
  bit kept;
  // A NaN by its bits, so with no comparison
  function automatic bit isNan(real v);
    return ($realtobits(v) & 64'h7fff_ffff_ffff_ffff) > 64'h7ff0_0000_0000_0000;
  endfunction
  initial begin
    fe = invalid_observable() != 0;
    if (!fe)
      $write("%%Warning: The invalid operation exception is not observable, so not checked\n");
    snan1 = $bitstoreal(snan_bits(1));
    snan2 = $bitstoreal(snan_bits(2));
    kept = $realtobits(snan1) == snan_bits(1) && $realtobits(snan2) == snan_bits(2);
    if (!kept) $write("%%Warning: Signaling NaNs are not kept, so their checks are skipped\n");
    q = '{snan1};
    clear_invalid();
    r = q.unique;
    `checkinv;
    `checkh(r.size(), 1);
    `checkh(isNan(r[0]), 1'b1);
    if (kept) begin
      `checkh($realtobits(r[0]), 64'h7ff0_0000_0000_0001);
    end
    q = '{snan1, 1.5, snan2, 1.5};
    clear_invalid();
    r = q.unique;
    `checkinv;
    `checkh(r.size(), 3);
    `checkh(r.find with (isNan(item)).size(), 2);
    if (kept) begin
      `checkh(r.find with ($realtobits(item) == 64'h7ff0_0000_0000_0001).size(), 1);
      `checkh(r.find with ($realtobits(item) == 64'hfff0_0000_0000_0002).size(), 1);
    end
    `checkh(r.find with ($realtobits(item) == $realtobits(1.5)).size(), 1);
    clear_invalid();
    ri = q.unique_index;
    `checkinv;
    ri.sort;
    // Either 1.5 may be kept
    `checkh(ri.size(), 3);
    `checkh(ri[0], 0);
    `checkh(ri[1] == 1 && ri[2] == 2 || ri[1] == 2 && ri[2] == 3, 1'b1);
    iq = '{4, 7, 9, 11};
    clear_invalid();
    iv = iq.unique_index with (item < 8 ? snan1 : 2.5);
    `checkinv;
    iv.sort;
    `checkh(iv.size(), 3);
    `checkh(iv[0], 0);
    `checkh(iv[1], 1);
    `checkh(iv[2] == 2 || iv[2] == 3, 1'b1);
    clear_invalid();
    iv = iq.unique with (item < 8 ? snan1 : 2.5);
    `checkinv;
    iv.sort;
    `checkh(iv.size(), 3);
    `checkh(iv[0], 4);
    `checkh(iv[1], 7);
    `checkh(iv[2] == 9 || iv[2] == 11, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
