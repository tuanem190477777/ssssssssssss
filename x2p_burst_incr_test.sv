`ifndef X2P_BURST_INCR_TEST_SV
`define X2P_BURST_INCR_TEST_SV

class x2p_burst_incr_test extends x2p_directed_test_base;
  `uvm_component_utils(x2p_burst_incr_test)

  function new(string name = "x2p_burst_incr_test", uvm_component parent = null);
    super.new(name, parent);
    expected_axi = 128;
    expected_apb = 1360;
  endfunction

  virtual task run_sequence();
    x2p_burst_incr_seq seq;
    seq = x2p_burst_incr_seq::type_id::create("seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);
  endtask
endclass

`endif
