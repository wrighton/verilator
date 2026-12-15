// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Class handles, all null as --savable rejects 'new', of a module, of a package and as static
// members of a class, alone or in arrays, queues and structures or as associative array keys,
// survive the save and restore (--savable)
class Obj;
  int n;
  event ev;  // Objects are not saved, so neither is what they hold
endclass
package P;
  Obj ph;
endpackage
class Store;
  static int q[$];
  static Obj h;
  static Obj hq[$];
endclass

module t (
    input clk
);
  typedef struct {
    int a;
    Obj h;
  } with_handle_t;
  integer cyc = 0;
  bit restored = 0;
  Obj h;
  Obj ha[2];
  Obj hq[$];
  int ka[Obj];
  with_handle_t s;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if ($test$plusargs("save_restore") != 0 && !restored) begin
      restored = 1;
      `checkd(h == null, 1'b1);
      `checkd(ha[0] == null && ha[1] == null, 1'b1);
      `checkd(hq.size(), 3);
      `checkd(hq[2] == null, 1'b1);
      `checkd(ka.size(), 1);
      `checkd(ka[null], 5);
      `checkd(s.a, 7);
      `checkd(s.h == null, 1'b1);
      `checkd(P::ph == null, 1'b1);
      `checkd(Store::q.size(), 2);
      `checkd(Store::q[1], 12);
      `checkd(Store::h == null, 1'b1);
      `checkd(Store::hq.size(), 2);
    end
    if (cyc == 0) begin
      ha[1] = h;
      hq = '{h, null, Store::h};
      ka[h] = 5;
      s.a = 7;
      s.h = h;
      P::ph = Store::h;
      Store::q = '{11, 12};
      Store::hq = '{null, P::ph};
    end
    else if (cyc == 1) begin
      if ($test$plusargs("save_restore") != 0) begin
        // Don't allow the restored model to run from time 0, it must run from a restore
        $write("%%Error: didn't really restore\n");
        `stop;
      end
    end
    else if (cyc == 99) begin
      `checkd(hq.size(), 3);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
