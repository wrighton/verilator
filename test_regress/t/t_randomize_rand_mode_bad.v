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

  interface class Iface;
  endclass

  class Impl implements Iface;
    rand int m_val;
  endclass

  function automatic Iface get_iface();
    automatic Impl impl = new;
    return impl;
  endfunction

  // An interface class handle has no random variables nor constraints (IEEE 1800-2023 8.26.9)
  initial begin
    automatic Impl impl = new;
    automatic Iface iface = impl;
    iface.rand_mode(0);
    get_iface().rand_mode(1);
    iface.constraint_mode(0);
  end

  class OneElem;
    rand int m_arr[1];
    int m_vals[2];
    constraint c_arr {m_arr[0] > 0;}

    function void set_sum_mode;
      m_arr.sum().rand_mode(0);
    endfunction
  endclass

  // A reduction is a value, also of an array with one element
  initial begin
    automatic OneElem o = new;
    int m;
    o.m_arr.product().rand_mode(0);
    m = o.m_arr.xor().rand_mode();
  end

  // rand_mode(0) and constraint_mode(0) have no value to call a mode method on
  initial begin
    automatic OneElem o = new;
    int q[$];
    q.sum().rand_mode(0).rand_mode(0);
    o.rand_mode(0).constraint_mode(0);
    o.c_arr.constraint_mode(0).rand_mode(0);
  end

  // Elements of arrays that are not random are not random variables
  initial begin
    int fixed_arr[2];
    int dyn_arr[];
    int que[$];
    int assoc[int];
    int wild[*];
    fixed_arr[0].rand_mode(0);
    dyn_arr[0].rand_mode(0);
    que[0].rand_mode(0);
    assoc[0].rand_mode(0);
    wild[0].rand_mode(0);
  end

  // Also of a member array, and with a reduction in the index
  initial begin
    automatic OneElem o = new;
    int one[1];
    int arr[2];
    o.m_vals[1].rand_mode(0);
    arr[one.sum()].rand_mode(0);
  end
endmodule
