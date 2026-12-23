// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The value of a real output or inout argument, or of an integral one with a real actual, is
// passed back to the actual on the return (IEEE 1800-2023 13.5), converted as by an
// assignment (6.12.1), also to an element of a queue or an associative array

module t;
  task cp_r(output real dst, input real src);
    dst = src;
  endtask

  function automatic void fn_r(output real dst, input real src);
    dst = src;
  endfunction

  function automatic void inc_r(inout real dst);
    dst = dst + 2.5;
  endfunction

  function automatic void fn_l(output longint dst, input longint src);
    dst = src;
  endfunction

  function automatic void fn_i(output int dst, input int src);
    dst = src;
  endfunction

  function automatic bit fb_r(output real dst, input real src);
    dst = src;
    return 1'b1;
  endfunction

  class Cls;
    function void m_r(output real dst, input real src);
      dst = src;
    endfunction
  endclass

  int calls = 0;
  function automatic int idx(int i);
    ++calls;
    return i;
  endfunction

  initial begin
    // A real output written to an element of a queue or an associative array, converted
    // by rounding (IEEE 1800-2023 6.12.1)
    begin
      automatic real vals[5] = '{-7.5, -2.5, 2.5, 7.6, 3.4};
      automatic int rounded[5] = '{-8, -3, 3, 8, 3};
      automatic Cls c = new;
      foreach (vals[i]) begin
        begin
          int q[$];
          q = '{0, 0, 0};
          cp_r(q[1], vals[i]);
          `checkh(q[1], rounded[i]);
          fn_r(q[2], vals[i]);
          `checkh(q[2], rounded[i]);
          c.m_r(q[0], vals[i]);
          `checkh(q[0], rounded[i]);
          fn_r(q[idx(1)], vals[i] + 1.0);
          `checkh(q[1], rounded[i] + 1);
        end
        begin
          int aa[int];
          aa[5] = 0;
          fn_r(aa[5], vals[i]);
          `checkh(aa[5], rounded[i]);
          cp_r(aa[-1], vals[i]);
          `checkh(aa[-1], rounded[i]);
        end
        begin
          int q[$];
          q = '{1, 2};
          inc_r(q[1]);
          `checkh(q[1], 5);
        end
      end
      `checkh(calls, 5);
    end

    // An integral output written to a real variable or a queue element of reals
    begin
      automatic longint lvals[3] = '{64'sd12345678901, -64'sd3, 64'sd1 <<< 40};
      foreach (lvals[i]) begin
        real r;
        real rq[$];
        rq = '{0.0, 0.0};
        // verilator lint_off REALCVT
        fn_l(r, lvals[i]);
        `checkh($realtobits(r), $realtobits(real'(lvals[i])));
        fn_l(rq[1], lvals[i]);
        `checkh($realtobits(rq[1]), $realtobits(real'(lvals[i])));
        fn_i(rq[0], int'(lvals[i]));
        // verilator lint_on REALCVT
        `checkh($realtobits(rq[0]), $realtobits(real'(int'(lvals[i]))));
      end
    end

    // A call that a short circuit skips writes no output (IEEE 1800-2023 11.4.7)
    begin
      int q[$];
      bit en;
      bit ans;
      q = '{9, 9};
      calls = 0;
      en = calls != 0;
      ans = en && fb_r(q[idx(1)], 2.5);
      `checkh(ans, 1'b0);
      `checkh(q[1], 9);
      `checkh(calls, 0);
      en = !en;
      ans = en && fb_r(q[idx(1)], 2.5);
      `checkh(ans, 1'b1);
      `checkh(q[1], 3);
      `checkh(calls, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
