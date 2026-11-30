`ifndef X2P_BURST_INCR_SEQ_SV
`define X2P_BURST_INCR_SEQ_SV
class x2p_burst_incr_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_burst_incr_seq)
  function new(string name = "x2p_burst_incr_seq");
    super.new(name);
  endfunction
  protected virtual task run_scenario();
    for (int bytes = 1; bytes <= 8; bytes *= 2)
      for (int beats = 1; beats <= 16; beats++) begin
        bit [31:0] start_addr;
        // Retain a sub-word starting lane so longer narrow bursts cross a word.
        start_addr = access_addr + 256 * $urandom_range(3, 0) + bytes;
        write_then_read(start_addr, bytes, INCR, beats, $urandom, $urandom);
      end
  endtask
endclass
`endif
