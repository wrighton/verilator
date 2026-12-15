// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2024 Antmicro
// SPDX-License-Identifier: CC0-1.0

class Packet;
  int m_val;
  rand int m_other_val;
  rand logic [7:0] m_pack;
  Packet m_handles[2];

  task check_invalid_receivers;
    m_val.rand_mode(0);
    m_handles[0].m_val.rand_mode(0);
  endtask

  function Packet get_element;
    return m_handles[0];
  endfunction

  function int get_rand_mode;
    return rand_mode();
  endfunction
endclass

module t;
  Packet p;

  initial begin
    p = new;
    p.check_invalid_receivers();
    p.m_val.rand_mode(0);
    p.m_pack[0].rand_mode(0);
    $display("p.rand_mode()=%0d", p.rand_mode());
    $display(p.rand_mode(0));
    p.m_other_val.rand_mode();
    arr[0].rand_mode(0);
    p.m_val = p.m_handles[0].rand_mode();
    p.m_val = p.get_element().rand_mode();
    p.m_val = p.m_handles[0].rand_mode(0);
  end
  int arr[];

  function automatic Packet get_packet();
    return p;
  endfunction

  // A function or method call result is not a random variable, and is not
  // an object unless the call returns an object handle
  initial begin
    typedef enum {
      E_A,
      E_B
    } e_t;
    int q[$];
    int fa[2];
    string s;
    e_t e;
    int m;
    m = q.find() with (item > 0).rand_mode();
    q.find() with (item > 0).rand_mode(0);
    q.sum().rand_mode(0);
    fa.sum().rand_mode(0);
    s.len().rand_mode(0);
    e.name().rand_mode(0);
    m = p.get_rand_mode().rand_mode();
    p.get_rand_mode().rand_mode(1);
    m = get_packet().rand_mode();
    $display("%0d", get_packet().rand_mode(0));
  end
endmodule
