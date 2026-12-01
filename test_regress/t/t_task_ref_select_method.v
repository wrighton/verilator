// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A task not inlined, as a reference argument is a select, calling a method reading a member of
// its object

package p;
  class res #(
      type T = int
  );
    T val;
    function T read();
      return val;
    endfunction
    static function bit read_by_name(output T v);
      res #(T) r = new;
      v = r.read();
      return 1;
    endfunction
  endclass
  class envc;
    int x = 3;
  endclass
  task automatic init_q(ref int q[], ref int rxq[], input int inst = 0);
    envc e;
    if (!res#(envc)::read_by_name(e)) $stop;
    q = new[2 + inst];
    rxq = new[1];
  endtask
  // Suspends between reading the member and writing the argument
  task automatic count_q(ref int q[], input int n);
    res #(int) r = new;
    r.val = n;
    #1;
    q = new[r.read()];
  endtask
endpackage

class rxcfg;
  int hpq_test_q[];
endclass
class cfgc;
  rxcfg rx_cfg = new;
  static cfgc inst = new;
endclass
class deep;
  cfgc cfg = new;
endclass
class seqc;
  cfgc cfg = new;
  deep d = new;
  int hpq[];
  task body();
    p::init_q(.q(cfg.rx_cfg.hpq_test_q), .rxq(hpq));
    p::init_q(.q(d.cfg.rx_cfg.hpq_test_q), .rxq(hpq), .inst(1));
    p::init_q(.q(cfgc::inst.rx_cfg.hpq_test_q), .rxq(hpq), .inst(2));
  endtask
endclass

module t;
  initial begin
    automatic seqc s = new;
    automatic cfgc c1 = new;
    automatic cfgc c2 = new;
    s.body();
    `checkd(s.cfg.rx_cfg.hpq_test_q.size(), 2);
    `checkd(s.d.cfg.rx_cfg.hpq_test_q.size(), 3);
    `checkd(cfgc::inst.rx_cfg.hpq_test_q.size(), 4);
    `checkd(s.hpq.size(), 1);
    fork
      p::count_q(c1.rx_cfg.hpq_test_q, 5);
      p::count_q(c2.rx_cfg.hpq_test_q, 7);
    join
    `checkd(c1.rx_cfg.hpq_test_q.size(), 5);
    `checkd(c2.rx_cfg.hpq_test_q.size(), 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
