// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface bus_if;
  logic clk = 0;
  logic [7:0] bus = 0;
  logic [31:0] rst = 0;
endinterface

class Cfg;
  bit flags[8];
  bit [2:0] mode;
endclass

class Waiter;
  virtual bus_if m_vif;
  Cfg m_cfg;
  int m_clk_hits;
  int m_bus_hits;
  task wait_clk();
    forever begin
      @(posedge m_vif.clk);
      ++m_clk_hits;
    end
  endtask
  task wait_bus();
    forever begin
      @(posedge m_vif.bus);
      ++m_bus_hits;
    end
  endtask
endclass

module t;
  bus_if a ();
  bus_if b ();
  virtual bus_if vifs[2];

  // Triggers that do not only read small variables evaluate as before
  function automatic bit is_set(bit [31:0] v);
    return v[3];
  endfunction
  initial begin
    automatic int hits = 0;
    automatic string name = "";
    automatic bit [7:0] v1 = 0, v2 = 0, v3 = 0, v4 = 0, v5 = 0, v6 = 0, v7 = 0, v8 = 0, v9 = 0;
    automatic Cfg cfg = new;
    vifs[0] = a;
    vifs[1] = b;
    fork
      begin
        @(posedge vifs[1].clk);
        ++hits;
      end
      begin
        wait (name == "go");
        ++hits;
      end
      begin
        wait (is_set(a.rst));
        ++hits;
      end
      begin
        wait (cfg.flags[3]);
        ++hits;
      end
      begin
        wait ((v1 ^ v2 ^ v3 ^ v4 ^ v5 ^ v6 ^ v7 ^ v8 ^ v9) == 8'h1);
        ++hits;
      end
    join_none
    #200 name = "go";
    cfg.flags[3] = 1;
    v9 = 1;
    #1;
    `checkd(hits, 5);
  end

  // Waits on a virtual interface signal, which is retargeted, set to null and set again
  initial begin
    automatic Waiter w = new;
    w.m_vif = a;
    fork
      w.wait_clk();
    join_none
    #1 a.clk = 1;
    #1 a.clk = 0;
    #1;
    `checkd(w.m_clk_hits, 1);
    w.m_vif = b;
    #1 a.clk = 1;
    #1 a.clk = 0;
    #1;
    `checkd(w.m_clk_hits, 1);
    b.clk = 1;
    #1;
    `checkd(w.m_clk_hits, 2);
    w.m_vif = null;
    #1 b.clk = 0;
    #1 b.clk = 1;
    #1 b.clk = 0;
    w.m_vif = a;
    #1 a.clk = 1;
    #1;
    `checkd(w.m_clk_hits, 3);
  end

  // A posedge of a vector is a posedge of its least significant bit (IEEE 1800-2023 9.4.2),
  // and a change undone before the triggers are evaluated is no edge
  initial begin
    automatic Waiter w = new;
    w.m_vif = a;
    fork
      w.wait_bus();
    join_none
    #20 a.bus = 8'h80;
    #1;
    `checkd(w.m_bus_hits, 0);
    a.bus = 8'h81;
    #1;
    `checkd(w.m_bus_hits, 1);
    a.bus = 8'h80;
    a.bus = 8'h81;
    #1;
    `checkd(w.m_bus_hits, 1);
    a.bus = 8'h02;
    #1 a.bus = 8'h03;
    #1;
    `checkd(w.m_bus_hits, 2);
  end

  // Waits on class members and virtual interface vector bits, one process per element, written
  // through other handles, a 'ref' argument, a whole array assignment and a foreach loop
  task automatic set_ref(ref bit flag);
    flag = 1;
  endtask
  initial begin
    automatic Cfg cfg = new;
    automatic Cfg alias_cfg = cfg;
    automatic bit [7:0] seen = 0;
    automatic int order[$];
    for (int i = 0; i < 8; ++i) begin
      fork
        automatic int k = i;
        begin
          wait (cfg.flags[k]);
          seen[k] = 1;
          order.push_back(k);
        end
      join_none
    end
    #40;
    `checkd(seen, 8'h00);
    alias_cfg.flags[2] = 1;
    #1;
    `checkd(seen, 8'h04);
    set_ref(cfg.flags[5]);
    #1;
    `checkd(seen, 8'h24);
    cfg.flags = '{1, 0, 1, 0, 0, 1, 0, 0};
    #1;
    `checkd(seen, 8'h25);
    foreach (alias_cfg.flags[i]) alias_cfg.flags[i] = 1;
    #1;
    `checkd(seen, 8'hff);
    // Those woken together resume in the order they started waiting
    `checkd(order.size(), 8);
    `checkd(order[3], 1);
    `checkd(order[4], 3);
    `checkd(order[7], 7);
  end
  // Waits on a class member, written through another handle and by a 'ref' argument
  task automatic set_mode(ref bit [2:0] mode);
    mode = 3'd5;
  endtask
  initial begin
    automatic Cfg cfg = new;
    automatic Cfg alias_cfg = cfg;
    automatic int stage = 0;
    fork
      begin
        wait (cfg.mode == 3'd3);
        stage = 1;
        wait (cfg.mode == 3'd5);
        stage = 2;
      end
    join_none
    #50 alias_cfg.mode = 3'd1;
    #1;
    `checkd(stage, 0);
    alias_cfg.mode = 3'd3;
    #1;
    `checkd(stage, 1);
    set_mode(alias_cfg.mode);
    #1;
    `checkd(stage, 2);
  end

  // A process for each bit of a vector, waiting for it to be set and to be cleared in turn. They
  // begin from the top bit down.
  int unsigned set_seen[32];
  int unsigned clear_seen[32];
  int woken[$];  // Bits set, and 100 more if cleared
  initial begin
    for (int i = 31; i >= 0; --i) begin
      fork
        automatic int own = i;
        forever begin
          wait (a.rst[own]);
          ++set_seen[own];
          woken.push_back(own);
          wait (!a.rst[own]);
          ++clear_seen[own];
          woken.push_back(100 + own);
        end
      join_none
    end
    #60 a.rst[17] = 1'b1;
    #1;
    `checkd(woken.size(), 1);
    `checkd(woken.pop_front(), 17);
    a.rst = '1;
    #1;
    // All others, in the order they began to wait
    `checkd(woken.size(), 31);
    for (int i = 31; i >= 0; --i) if (i != 17) `checkd(woken.pop_front(), i);
    a.rst = '0;
    #1;
    // Bit 17 has waited for this the longest
    `checkd(woken.size(), 32);
    `checkd(woken.pop_front(), 117);
    for (int i = 31; i >= 0; --i) if (i != 17) `checkd(woken.pop_front(), 100 + i);
    a.rst[9] = 1'b1;
    #1;
    `checkd(woken.size(), 1);
    foreach (set_seen[i]) `checkd(set_seen[i], i == 9 ? 2 : 1);
    foreach (clear_seen[i]) `checkd(clear_seen[i], 1);
  end

  // After the last of the checks above
  initial begin
    #250;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
