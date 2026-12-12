// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  int q[$];
  int r;

  function automatic void set_val(ref int lhs, input int rhs);
    lhs = rhs;
  endfunction

  initial begin
    q = {60, 50, 40};
    set_val(q[$-1], 30);
    q[$-2] = 20;

    r = q[$];
    if (r != 40) $stop;

    r = q[$-1];
    if (r != 30) $stop;

    q = q[0:$-1];  // void'(q.pop_back()) or q.delete(q.size-1)
    if (q.size != 2) $stop;
    if (q[0] != 20) $stop;
    if (q[1] != 30) $stop;

    q = {20, 30, 40};
    q = q[$-1:$];
    if (q.size != 2) $stop;
    if (q[0] != 30) $stop;
    if (q[1] != 40) $stop;

    // An index relative to '$' may add to it, '$+1' being one past the back (IEEE 1800-2023 7.10.1)
    begin
      int qp[$];
      int sp[$];
      int k;
      int unsigned u;
      longint l;
      bit signed [32:0] k33;
      qp = {10, 20};
      k = 1;
      u = 1;
      l = 1;
      k33 = -1;
      // Reading past the back gives the default value
      `checkd(qp[$+1], 0);
      `checkd(qp[k+$], 0);
      // Writing one past the back appends
      qp[$+1] = 30;
      `checkd(qp.size(), 3);
      `checkd(qp[2], 30);
      qp[1+$] = 40;
      `checkd(qp.size(), 4);
      `checkd(qp[3], 40);
      qp[$+k] = 50;
      `checkd(qp.size(), 5);
      `checkd(qp[4], 50);
      qp[$+u] = 60;
      `checkd(qp.size(), 6);
      `checkd(qp[5], 60);
      qp[$+l] = 70;
      `checkd(qp.size(), 7);
      `checkd(qp[6], 70);
      set_val(qp[$+1], 80);
      `checkd(qp.size(), 8);
      `checkd(qp[7], 80);
      // Writing further past the back is ignored
      qp[$+2] = 90;
      qp[$+(u+u)] = 90;
      `checkd(qp.size(), 8);
      // A negative offset counts back from '$'
      `checkd(qp[$+(-1)], 70);
      `checkd(qp[$+(-k)], 70);
      `checkd(qp[$+(-l)], 70);
      // An offset wider than '$' counts the same
      `checkd(qp[$+k33], 70);
      `checkd(qp[k33+$], 70);
      sp = qp[5:$+k33];
      `checkd(sp.size(), 2);
      `checkd(sp[1], 70);
      // An unsigned offset wraps at its width, as '$' plus it does
      `checkd(qp[$+32'hffff_fffe], 60);
      qp[$+64'hffff_ffff_ffff_ffff] = 75;
      `checkd(qp.size(), 8);
      `checkd(qp[6], 75);
      // A slice bound past the back is the back
      sp = qp[6:$+1];
      `checkd(sp.size(), 2);
      `checkd(sp[0], 75);
      `checkd(sp[1], 80);
      sp = qp[$+(-1):$+u];
      `checkd(sp.size(), 2);
      `checkd(sp[0], 75);
      `checkd(sp[1], 80);
      sp = qp[$+1:$+k];
      `checkd(sp.size(), 0);
      // Writing one past the back of an empty queue appends
      sp[$+1] = 5;
      `checkd(sp.size(), 1);
      `checkd(sp[0], 5);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
