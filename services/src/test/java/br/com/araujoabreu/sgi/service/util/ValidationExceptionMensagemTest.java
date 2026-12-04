package br.com.araujoabreu.sgi.service.util;

import static org.junit.Assert.assertEquals;

import java.util.Arrays;

import org.junit.Test;

import br.com.fasolti.commons.lang.ValidationException;
import br.com.fasolti.commons.util.ServiceErrorInfo;
import br.com.fasolti.commons.util.ServiceErrorType;

/**
 * As telas leem o {@code message} da resposta de erro, que é o {@code getMessage()} da
 * {@link ValidationException}. O cadastro de cliente compara esse texto com
 * "Erro de conexão, login, ou dados." para abrir o preenchimento manual (T-053).
 */
public class ValidationExceptionMensagemTest {

	private static final String ERRO_CONEXAO = "Erro de conexão, login, ou dados.";

	@Test
	public void mensagemEhOTextoDaValidacao() {
		assertEquals(ERRO_CONEXAO, new ValidationException("consultarCpf", ERRO_CONEXAO).getMessage());
	}

	@Test
	public void reembrulhoDoClienteServiceMantemOTexto() {
		// Como faz o ClienteServiceImpl.consultarDocumento.
		ValidationException original = new ValidationException("consultarCpf", ERRO_CONEXAO);
		ValidationException reembrulhada = new ValidationException("ValidationException", original.getMessage());
		assertEquals(ERRO_CONEXAO, reembrulhada.getMessage());
	}

	@Test
	public void semParametrosUsaOCodigo() {
		ServiceErrorInfo semTexto = new ServiceErrorInfo(ServiceErrorType.VALIDATION, "codigoSemTexto");
		assertEquals("codigoSemTexto", new ValidationException(semTexto).getMessage());
	}

	@Test
	public void variosErrosUmPorLinha() {
		ValidationException e = new ValidationException(Arrays.asList(
			new ServiceErrorInfo(ServiceErrorType.VALIDATION, "a", "Primeiro."),
			new ServiceErrorInfo(ServiceErrorType.VALIDATION, "b")));
		assertEquals("Primeiro.\nb", e.getMessage());
	}
}
