// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2024 Antmicro
// SPDX-License-Identifier: CC0-1.0

class Packet;
  rand int m_dyn_arr[];
  rand int m_queue[$];
  rand int m_unp_arr[10];
  rand struct {int y;} m_struct;
endclass

module t;
  initial begin
    automatic Packet p = new;
    p.m_dyn_arr[0].rand_mode(0);
    p.m_queue[$].rand_mode(0);
    p.m_unp_arr[0].rand_mode(0);
    p.m_struct.y.rand_mode(0);
  end

  class AssocPacket;
    rand int m_assoc[int];
    rand int m_wild[*];
  endclass

  initial begin
    automatic AssocPacket p = new;
    p.m_assoc[1].rand_mode(0);
    p.m_wild[1].rand_mode(0);
  end

  function automatic Packet get_packet(Packet p);
    return p;
  endfunction

  // rand_mode() of an object handle returned by a function or method call
  initial begin
    automatic Packet p = new;
    automatic Packet q[$] = {p};
    get_packet(p).rand_mode(0);
    q.pop_front().rand_mode(1);
  end

  // rand_mode() of an object handle element of an array that is not random
  initial begin
    automatic Packet p = new;
    automatic Packet handles[2] = '{p, p};
    handles[0].rand_mode(0);
  end
endmodule
