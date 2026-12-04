package br.com.fasolti.commons.lang;

import br.com.fasolti.commons.util.ServiceErrorInfo;
import br.com.fasolti.commons.util.ServiceErrorType;
import com.google.common.collect.ImmutableList;

import java.util.List;

/**
 * Usado nas validações de regras de negócios da aplicação.
 */
public class ValidationException extends ServiceException {

	private final List<ServiceErrorInfo> errorInfoList;

	public ValidationException(ServiceErrorInfo errorInfo) {
		super("Erro de validação: " + errorInfo.getCode());
		this.errorInfoList = ImmutableList.of(errorInfo);
	}

	public ValidationException(List<ServiceErrorInfo> errorInfoList) {
		super("Múltiplos erros de validação");
		this.errorInfoList = ImmutableList.copyOf(errorInfoList);
	}

	public ValidationException(String code, Object ... params) {
		this(new ServiceErrorInfo(ServiceErrorType.VALIDATION, code, params));
	}

	@Deprecated
	public ValidationException(String message) {
		this(new ServiceErrorInfo(ServiceErrorType.VALIDATION, ServiceErrorInfo.TYPE_UNKNOWN, message));
	}

	public List<ServiceErrorInfo> getErrorInfo() {
		return errorInfoList;
	}

	/**
	 * O texto de cada erro, um por linha: os parâmetros, que no SGI trazem a mensagem para o usuário
	 * (ex. {@code new ValidationException("ValidationException", "CPF já cadastrado.")}), ou o código,
	 * se não houver parâmetros. As telas mostram e comparam este texto (T-053).
	 */
	@Override
	public String getMessage() {
		StringBuilder b = new StringBuilder();

		for (ServiceErrorInfo errorInfo : errorInfoList) {
			if (b.length() > 0) {
				b.append('\n');
			}
			List<Object> params = errorInfo.getParams();
			if (params == null || params.isEmpty()) {
				b.append(errorInfo.getCode());
			} else {
				for (int i = 0; i < params.size(); i++) {
					b.append(i == 0 ? "" : " ").append(params.get(i));
				}
			}
		}

		return b.toString();
	}
}
